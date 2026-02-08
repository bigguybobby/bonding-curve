// SPDX-License-Identifier: MIT
pragma solidity ^0.8.20;

/// @title BondingCurve — Linear bonding curve token with buy/sell
/// @notice Price = basePrice + slope * totalSupply. Buy mints, sell burns.
contract BondingCurve {
    string public name;
    string public symbol;
    uint8 public constant decimals = 18;
    uint256 public totalSupply;
    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    uint256 public basePrice;   // wei per token at supply=0
    uint256 public slope;       // wei increase per token of supply
    uint256 public reserveBalance;

    address public owner;
    bool public tradingOpen;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);
    event Buy(address indexed buyer, uint256 tokens, uint256 cost);
    event Sell(address indexed seller, uint256 tokens, uint256 refund);

    modifier onlyOwner() { require(msg.sender == owner, "not owner"); _; }

    constructor(string memory _name, string memory _symbol, uint256 _basePrice, uint256 _slope) {
        require(bytes(_name).length > 0, "empty name");
        require(_basePrice > 0, "zero base price");
        require(_slope > 0, "zero slope");
        name = _name;
        symbol = _symbol;
        basePrice = _basePrice;
        slope = _slope;
        owner = msg.sender;
        tradingOpen = true;
    }

    /// @notice Current price per token (at current supply level)
    function currentPrice() public view returns (uint256) {
        return basePrice + (slope * totalSupply) / 1e18;
    }

    /// @notice Cost to buy `amount` tokens (integral of linear curve)
    function getBuyCost(uint256 amount) public view returns (uint256) {
        return _areaCost(totalSupply, amount);
    }

    /// @notice Refund for selling `amount` tokens
    function getSellRefund(uint256 amount) public view returns (uint256) {
        require(amount <= totalSupply, "exceeds supply");
        return _areaCost(totalSupply - amount, amount);
    }

    /// @notice Buy tokens with ETH
    function buy(uint256 minTokens) external payable {
        require(tradingOpen, "trading closed");
        require(msg.value > 0, "zero value");

        // Binary search for token amount
        uint256 lo = 0;
        uint256 hi = (msg.value * 1e18) / basePrice + 1e18; // upper bound
        while (lo < hi) {
            uint256 mid = (lo + hi + 1) / 2;
            if (_areaCost(totalSupply, mid) <= msg.value) lo = mid;
            else hi = mid - 1;
        }
        uint256 tokens = lo;
        require(tokens >= minTokens, "slippage");
        require(tokens > 0, "zero tokens");

        uint256 cost = _areaCost(totalSupply, tokens);
        _mint(msg.sender, tokens);
        reserveBalance += cost;

        // Refund excess
        uint256 excess = msg.value - cost;
        if (excess > 0) {
            (bool ok,) = msg.sender.call{value: excess}("");
            require(ok, "refund failed");
        }

        emit Buy(msg.sender, tokens, cost);
    }

    /// @notice Sell tokens for ETH
    function sell(uint256 amount, uint256 minRefund) external {
        require(tradingOpen, "trading closed");
        require(amount > 0, "zero amount");
        require(balanceOf[msg.sender] >= amount, "insufficient balance");

        uint256 refund = _areaCost(totalSupply - amount, amount);
        require(refund >= minRefund, "slippage");

        _burn(msg.sender, amount);
        reserveBalance -= refund;
        (bool ok,) = msg.sender.call{value: refund}("");
        require(ok, "transfer failed");

        emit Sell(msg.sender, amount, refund);
    }

    function setTrading(bool _open) external onlyOwner { tradingOpen = _open; }

    // ─── ERC20 ───────────────────────────────────────────────────────
    function approve(address spender, uint256 value) external returns (bool) {
        allowance[msg.sender][spender] = value;
        emit Approval(msg.sender, spender, value);
        return true;
    }

    function transfer(address to, uint256 value) external returns (bool) {
        return _transfer(msg.sender, to, value);
    }

    function transferFrom(address from, address to, uint256 value) external returns (bool) {
        require(allowance[from][msg.sender] >= value, "allowance");
        allowance[from][msg.sender] -= value;
        return _transfer(from, to, value);
    }

    // ─── Internal ────────────────────────────────────────────────────
    function _transfer(address from, address to, uint256 value) internal returns (bool) {
        require(to != address(0), "zero address");
        require(balanceOf[from] >= value, "insufficient");
        balanceOf[from] -= value;
        balanceOf[to] += value;
        emit Transfer(from, to, value);
        return true;
    }

    function _mint(address to, uint256 amount) internal {
        totalSupply += amount;
        balanceOf[to] += amount;
        emit Transfer(address(0), to, amount);
    }

    function _burn(address from, uint256 amount) internal {
        balanceOf[from] -= amount;
        totalSupply -= amount;
        emit Transfer(from, address(0), amount);
    }

    /// @dev Area under linear curve from supply `s` for `n` tokens
    /// cost = n * basePrice + slope * (s*n + n*(n-1)/2) / 1e18
    function _areaCost(uint256 s, uint256 n) internal view returns (uint256) {
        return (n * basePrice + slope * (s * n + n * (n - 1) / 2)) / 1e18;
    }
}
