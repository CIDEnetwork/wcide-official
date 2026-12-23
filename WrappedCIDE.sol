// SPDX-License-Identifier: MIT
pragma solidity ^0.8.24;

/**
 * @title Wrapped CIDE (wCIDE) — Official 1:1 CIDE Mainnet-Backed ERC-20 / BEP-20 Token
 * @notice Enables 1-click MetaMask, Binance Wallet, Trust Wallet, Uniswap, PancakeSwap,
 *         1inch, KyberSwap, and MetaMask Swap trading directly into 0x... EVM wallets
 *         with ZERO manual cide1... address entry.
 *
 * Security Invariants:
 *  - Decimals = 8 (1:1 exact atomic parity with CIDE L1 Mainnet 1e8 precision; zero rounding dust)
 *  - Hard immutable cap = 225,000,000 wCIDE (22,500,000,000,000,000 atomic units)
 *  - Zero transfer tax / zero rebase / zero blacklist (100% Uniswap v2/v3/v4 & aggregator compatible)
 *  - Minting strictly restricted to Multi-Sig Custody Bridge Authority (1:1 backed by locked CIDE L1)
 *  - Anyone can burn their own wCIDE with a cide1... Mainnet destination for 1:1 native CIDE unwrap
 */
contract WrappedCIDE {
    string public constant name = "Wrapped CIDE";
    string public constant symbol = "wCIDE";
    uint8 public constant decimals = 8;
    uint256 public constant MAX_SUPPLY = 225_000_000 * (10 ** 8);

    uint256 public totalSupply;
    address public bridgeAuthority; // Owner + 3/4 Founders Multi-Sig (Safe / Timelock)
    address public pendingBridgeAuthority;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;
    mapping(bytes32 => bool) public processedCideL1Deposits;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event WrappedFromCideL1(bytes32 indexed cideL1TxHash, address indexed to, uint256 amount);
    event UnwrapToCideL1(address indexed from, string cideL1Recipient, uint256 amount);
    event BridgeAuthorityProposed(address indexed currentAuthority, address indexed proposedAuthority);
    event BridgeAuthorityTransferred(address indexed previousAuthority, address indexed newAuthority);

    modifier onlyBridgeAuthority() {
        require(msg.sender == bridgeAuthority, "WCIDE: UNAUTHORIZED");
        _;
    }

    constructor(address initialBridgeAuthority) {
        require(initialBridgeAuthority != address(0), "WCIDE: ZERO_AUTHORITY");
        bridgeAuthority = initialBridgeAuthority;
        emit BridgeAuthorityTransferred(address(0), initialBridgeAuthority);
    }

    function approve(address spender, uint256 amount) external returns (bool) {
        require(spender != address(0), "WCIDE: ZERO_SPENDER");
        allowance[msg.sender][spender] = amount;
        emit Approval(msg.sender, spender, amount);
        return true;
    }

    function transfer(address to, uint256 amount) external returns (bool) {
        _transfer(msg.sender, to, amount);
        return true;
    }

    function transferFrom(address from, address to, uint256 amount) external returns (bool) {
        uint256 currentAllowance = allowance[from][msg.sender];
        require(currentAllowance >= amount, "WCIDE: INSUFFICIENT_ALLOWANCE");
        unchecked {
            if (currentAllowance != type(uint256).max) {
                allowance[from][msg.sender] = currentAllowance - amount;
                emit Approval(from, msg.sender, allowance[from][msg.sender]);
            }
        }
        _transfer(from, to, amount);
        return true;
    }

    /**
     * @notice Mints 1:1 wCIDE backed by a verified CIDE L1 Mainnet lock transaction.
     *         Replay-protected by `cideL1TxHash` and hard-capped at MAX_SUPPLY.
     */
    function mintBacked(address to, uint256 amount, bytes32 cideL1TxHash) external onlyBridgeAuthority {
        require(to != address(0), "WCIDE: ZERO_RECIPIENT");
        require(amount > 0, "WCIDE: ZERO_AMOUNT");
        require(cideL1TxHash != bytes32(0), "WCIDE: EMPTY_L1_PROOF");
        require(!processedCideL1Deposits[cideL1TxHash], "WCIDE: REPLAY_BLOCKED");
        require(totalSupply + amount <= MAX_SUPPLY, "WCIDE: MAX_SUPPLY_EXCEEDED");

        processedCideL1Deposits[cideL1TxHash] = true;
        totalSupply += amount;
        balanceOf[to] += amount;

        emit Transfer(address(0), to, amount);
        emit WrappedFromCideL1(cideL1TxHash, to, amount);
    }

    /**
     * @notice Burns caller's wCIDE to redeem 1:1 native CIDE on CIDE L1 Mainnet.
     */
    function unwrapToCideL1(uint256 amount, string calldata cideL1Recipient) external {
        require(amount > 0, "WCIDE: ZERO_AMOUNT");
        require(bytes(cideL1Recipient).length >= 25, "WCIDE: INVALID_CIDE1_ADDRESS");
        require(balanceOf[msg.sender] >= amount, "WCIDE: INSUFFICIENT_BALANCE");

        unchecked {
            balanceOf[msg.sender] -= amount;
            totalSupply -= amount;
        }
        emit Transfer(msg.sender, address(0), amount);
        emit UnwrapToCideL1(msg.sender, cideL1Recipient, amount);
    }

    /**
     * @notice Two-step governance transfer so bridgeAuthority can never be lost by typo.
     */
    function proposeBridgeAuthority(address newAuthority) external onlyBridgeAuthority {
        require(newAuthority != address(0), "WCIDE: ZERO_AUTHORITY");
        pendingBridgeAuthority = newAuthority;
        emit BridgeAuthorityProposed(bridgeAuthority, newAuthority);
    }

    function acceptBridgeAuthority() external {
        require(msg.sender == pendingBridgeAuthority, "WCIDE: NOT_PENDING_AUTHORITY");
        address prev = bridgeAuthority;
        bridgeAuthority = pendingBridgeAuthority;
        pendingBridgeAuthority = address(0);
        emit BridgeAuthorityTransferred(prev, bridgeAuthority);
    }

    function _transfer(address from, address to, uint256 amount) internal {
        require(to != address(0), "WCIDE: ZERO_RECIPIENT");
        uint256 fromBal = balanceOf[from];
        require(fromBal >= amount, "WCIDE: INSUFFICIENT_BALANCE");
        unchecked {
            balanceOf[from] = fromBal - amount;
            balanceOf[to] += amount;
        }
        emit Transfer(from, to, amount);
    }
}
