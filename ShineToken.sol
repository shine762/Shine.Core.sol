pragma solidity ^0.8.20;

contract ShineToken {
    string public constant name = "Shine Token";
    string public constant symbol = "SHINE";
    uint8 public constant decimals = 18;
    uint256 public constant totalSupply = 10_000_000_000 * 10**18;

    mapping(address => uint256) public balanceOf;
    mapping(address => mapping(address => uint256)) public allowance;

    event Transfer(address indexed from, address indexed to, uint256 value);
    event Approval(address indexed owner, address indexed spender, uint256 value);

    constructor() {
        balanceOf[msg.sender] = totalSupply;
        emit Transfer(address(0), msg.sender, totalSupply);
    }

    function transfer(address _to, uint256 _value) external returns (bool) {
        require(_to != address(0), "Zero address");
        require(balanceOf[msg.sender] >= _value, "Insufficient balance");
        unchecked {
            balanceOf[msg.sender] -= _value;
            balanceOf[_to] += _value;
        }
        emit Transfer(msg.sender, _to, _value);
        return true;
    }

    function approve(address _spender, uint256 _value) external returns (bool) {
        allowance[msg.sender][_spender] = _value;
        emit Approval(msg.sender, _spender, _value);
        return true;
    }

    function transferFrom(address _from, address _to, uint256 _value) external returns (bool) {
        require(_to != address(0), "Zero address");
        require(balanceOf[_from] >= _value, "Insufficient balance");
        uint256 allowed = allowance[_from][msg.sender];
        require(allowed >= _value, "Allowance exceeded");
        if (allowed != type(uint256).max) {
            unchecked {
                allowance[_from][msg.sender] = allowed - _value;
            }
        }
        unchecked {
            balanceOf[_from] -= _value;
            balanceOf[_to] += _value;
        }
        emit Transfer(_from, _to, _value);
        return true;
    }
}
