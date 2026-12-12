pragma solidity ^0.8.20;

interface IERC20Vault {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
}

interface IWBNB {
    function deposit() external payable;
    function withdraw(uint256 wad) external;
}

interface IShineCore {
    function distributeTradingProfit(address _user, uint256 _profitAmount) external;
    function distributeTradingSplit(address _user, uint256 _grossUserProfit, uint256 _globalDivSlice, uint256 _teamProfitAmount) external;
    function getClaimableGlobalDividend(address _user) external view returns (uint256);
    function claimGlobalDividendFor(address _user) external returns (uint256);
    function resetSlotsForPrincipalClaim(address _user) external returns (uint256);
}

interface IPancakeV3SwapRouter {
    struct ExactInputSingleParams {
        address tokenIn;
        address tokenOut;
        uint24 fee;
        address recipient;
        uint256 deadline;
        uint256 amountIn;
        uint256 amountOutMinimum;
        uint160 sqrtPriceLimitX96;
    }
    struct ExactInputParams {
        bytes path;
        address recipient;
        uint256 deadline;
        uint256 amountIn;
        uint256 amountOutMinimum;
    }
    function exactInputSingle(ExactInputSingleParams calldata params) external payable returns (uint256 amountOut);
    function exactInput(ExactInputParams calldata params) external payable returns (uint256 amountOut);
}

interface IPancakeV2Router {
    function swapExactTokensForTokensSupportingFeeOnTransferTokens(
        uint256 amountIn,
        uint256 amountOutMin,
        address[] calldata path,
        address to,
        uint256 deadline
    ) external;
}

contract ShineVault {
    IERC20Vault public usdtToken;
    address public coreContract;
    address public botExecutor;
    address public profitSigner;
    address public rootOwner;
    address public feeWallet;
    address public wbnbAddress;
    uint256 private locked = 1;

    mapping(address => bool) public approvedRouters;
    mapping(address => bool) public whitelistedTokens;
    mapping(address => uint256) public claimedTradingProfit;
    mapping(address => uint256) public claimedTeamProfit;
    mapping(address => uint256) public depositedGlobalDivFromUser;
    mapping(address => mapping(address => uint256)) public userManualBalances;
    mapping(address => uint256) public reservedManualTotals;
    mapping(address => uint256) public totalPrincipalClaimed;
    mapping(address => uint256) public principalClaimNonce;

    event FundsReceived(address indexed from, uint256 amount);
    event ProfitHarvested(address indexed user, uint256 profitAmount);
    event TradingProfitClaimed(address indexed user, uint256 amount, uint256 totalClaimed);
    event AllRewardsClaimed(address indexed user, uint256 tradingClaimed, uint256 teamClaimed, uint256 globalDivClaimed);
    event VaultSwapExecuted(address indexed tokenIn, address indexed tokenOut, uint256 amountIn, uint256 amountOut, uint256 ownerFee);
    event ManualDeposited(address indexed user, address indexed token, uint256 amount);
    event ManualWithdrawn(address indexed user, address indexed token, uint256 amount, bool unwrappedBnb);
    event ManualSwapExecuted(address indexed user, address indexed tokenIn, address indexed tokenOut, uint256 amountIn, uint256 amountOut, uint256 ownerFeeUsdt);
    event BotPrincipalClaimed(address indexed user, uint256 payoutUsdt, uint256 releasedCoreCapital);
    event BnbGasPoolUpdated(address indexed sender, uint256 amount, bool isDeposit);

    modifier onlyAuthorized() {
        require(msg.sender == botExecutor || msg.sender == rootOwner, "Unauthorized");
        _;
    }

    modifier nonReentrant() {
        require(locked == 1, "Reentrancy");
        locked = 2;
        _;
        locked = 1;
    }

    constructor(address _usdtToken, address _coreContract, address _botExecutor) {
        usdtToken = IERC20Vault(_usdtToken);
        coreContract = _coreContract;
        botExecutor = _botExecutor;
        profitSigner = _botExecutor;
        rootOwner = msg.sender;
        feeWallet = 0x1BCb5a7D8a987eADBe7fE63b4746E51Bb5B01138;
        whitelistedTokens[_usdtToken] = true;
        if (block.chainid == 56) {
            approvedRouters[0x1b81D678ffb9C0263b24A97847620C99d213eB14] = true;
            approvedRouters[0x10ED43C718714eb63d5aA57B78B54704E256024E] = true;
            wbnbAddress = 0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c;
            whitelistedTokens[0xbb4CdB9CBd36B01bD1cBaEBF2De08d9173bc095c] = true;
            whitelistedTokens[0x570A5D26f7765Ecb712C0924E4De545B89fD43dF] = true;
            whitelistedTokens[0x2170Ed0880ac9A755fd29B2688956BD959F933F8] = true;
            whitelistedTokens[0x7130d2A12B9BCbFAe4f2634d864A1Ee1Ce3Ead9c] = true;
            whitelistedTokens[0xCE7de646e7208a4Ef112cb6ed5038FA6cC6b12e3] = true;
            whitelistedTokens[0x080205bE391Ad86a31F7cc1A947c3c438188ae71] = true;
        } else {
            approvedRouters[0x1b81D678ffb9C0263b24A97847620C99d213eB14] = true;
            approvedRouters[0xD99D1c33F9fC3444f8101754aBC46c52416550D1] = true;
            wbnbAddress = 0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd;
            whitelistedTokens[0xae13d989daC2f0dEbFf460aC112a837C89BAa7cd] = true;
            whitelistedTokens[0x570A5D26f7765Ecb712C0924E4De545B89fD43dF] = true;
            whitelistedTokens[0xd66c6B4F0be8CE5b39D52E0Fd1344c389929B378] = true;
            whitelistedTokens[0x6ce8dA28E2f864420840cF74474eFf5fD80E65B8] = true;
            whitelistedTokens[0xCE7de646e7208a4Ef112cb6ed5038FA6cC6b12e3] = true;
            whitelistedTokens[0x080205bE391Ad86a31F7cc1A947c3c438188ae71] = true;
        }
    }

    receive() external payable {
        emit BnbGasPoolUpdated(msg.sender, msg.value, true);
    }

    function depositBnbGas() external payable {
        require(msg.value > 0, "Zero BNB");
        emit BnbGasPoolUpdated(msg.sender, msg.value, true);
    }

    function withdrawBnbGas(uint256 _amount) external nonReentrant {
        require(msg.sender == rootOwner, "Only owner");
        require(address(this).balance >= _amount && _amount > 0, "Insufficient BNB");
        (bool ok, ) = rootOwner.call{value: _amount}("");
        require(ok, "BNB transfer failed");
        emit BnbGasPoolUpdated(rootOwner, _amount, false);
    }

    function sendGasToExecutor(uint256 _amount) external nonReentrant {
        require(msg.sender == rootOwner, "Only owner");
        require(botExecutor != address(0) && address(this).balance >= _amount && _amount > 0, "Invalid executor/BNB");
        (bool ok, ) = botExecutor.call{value: _amount}("");
        require(ok, "Gas refill failed");
        emit BnbGasPoolUpdated(botExecutor, _amount, false);
    }

    function depositManualToken(address _token, uint256 _amount) external payable nonReentrant {
        if (msg.value > 0) {
            require(wbnbAddress != address(0), "WBNB missing");
            IWBNB(wbnbAddress).deposit{value: msg.value}();
            userManualBalances[msg.sender][wbnbAddress] += msg.value;
            reservedManualTotals[wbnbAddress] += msg.value;
            emit ManualDeposited(msg.sender, wbnbAddress, msg.value);
            return;
        }
        require(whitelistedTokens[_token], "Token not whitelisted");
        require(_amount > 0, "Zero amount");
        uint256 balBefore = IERC20Vault(_token).balanceOf(address(this));
        (bool ok, bytes memory d) = _token.call(abi.encodeWithSelector(IERC20Vault.transferFrom.selector, msg.sender, address(this), _amount));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "TFF");
        uint256 credited = IERC20Vault(_token).balanceOf(address(this)) - balBefore;
        require(credited > 0, "Zero credited");
        userManualBalances[msg.sender][_token] += credited;
        reservedManualTotals[_token] += credited;
        emit ManualDeposited(msg.sender, _token, credited);
    }

    function withdrawManualToken(address _token, uint256 _amount, bool _unwrapBnb) external nonReentrant {
        require(_amount > 0, "Zero amount");
        require(userManualBalances[msg.sender][_token] >= _amount, "Insufficient manual balance");
        userManualBalances[msg.sender][_token] -= _amount;
        reservedManualTotals[_token] -= _amount;

        if (_unwrapBnb && _token == wbnbAddress && wbnbAddress != address(0)) {
            IWBNB(wbnbAddress).withdraw(_amount);
            (bool okBnb, ) = msg.sender.call{value: _amount}("");
            require(okBnb, "BNB TF");
            emit ManualWithdrawn(msg.sender, _token, _amount, true);
            return;
        }

        (bool ok, bytes memory d) = _token.call(abi.encodeWithSelector(IERC20Vault.transfer.selector, msg.sender, _amount));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "TF");
        emit ManualWithdrawn(msg.sender, _token, _amount, false);
    }

    function _safeApprove(address _token, address _spender, uint256 _amount) internal {
        (bool okReset, bytes memory dReset) = _token.call(abi.encodeWithSelector(IERC20Vault.approve.selector, _spender, 0));
        require(okReset && (dReset.length == 0 || abi.decode(dReset, (bool))), "AP0");
        if (_amount > 0) {
            (bool okApp, bytes memory dApp) = _token.call(abi.encodeWithSelector(IERC20Vault.approve.selector, _spender, _amount));
            require(okApp && (dApp.length == 0 || abi.decode(dApp, (bool))), "AP");
        }
    }

    function _safeTransferOut(address _token, address _to, uint256 _amount) internal {
        if (_amount == 0) return;
        (bool ok, bytes memory d) = _token.call(abi.encodeWithSelector(IERC20Vault.transfer.selector, _to, _amount));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "TF");
    }

    function _verifyV3Path(bytes calldata _path, address _tokenIn, address _tokenOut) internal pure {
        require(_path.length >= 43, "Invalid path");
        address pathStart;
        address pathEnd;
        uint256 pathLen = _path.length;
        assembly {
            pathStart := shr(96, calldataload(_path.offset))
            pathEnd := shr(96, calldataload(add(_path.offset, sub(pathLen, 20))))
        }
        require(pathStart == _tokenIn && pathEnd == _tokenOut, "Path mismatch");
    }

    function _botPoolAvailable(address _token) internal view returns (uint256) {
        uint256 totalBal = IERC20Vault(_token).balanceOf(address(this));
        uint256 reserved = reservedManualTotals[_token];
        return totalBal > reserved ? totalBal - reserved : 0;
    }

    function executeVaultSwap(
        address _router,
        address _tokenIn,
        address _tokenOut,
        uint24 _fee,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _ownerFeeAmount,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router], "Router not approved");
        require(_tokenIn != address(0) && _tokenOut != address(0) && _tokenIn != _tokenOut, "Invalid tokens");
        require(_fee == 100 || _fee == 500 || _fee == 2500 || _fee == 10000, "Invalid fee tier");
        require(_amountIn > 0 && block.timestamp <= _deadline, "Invalid amount/deadline");
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(_botPoolAvailable(_tokenIn) >= (_amountIn + _ownerFeeAmount), "Insufficient bot pool");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            _safeTransferOut(_tokenIn, feeWallet, _ownerFeeAmount);
        }

        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, _amountIn);

        uint256 amountOut = IPancakeV3SwapRouter(_router).exactInputSingle(
            IPancakeV3SwapRouter.ExactInputSingleParams({
                tokenIn: _tokenIn,
                tokenOut: _tokenOut,
                fee: _fee,
                recipient: address(this),
                deadline: _deadline,
                amountIn: _amountIn,
                amountOutMinimum: _amountOutMin,
                sqrtPriceLimitX96: 0
            })
        );

        _safeApprove(_tokenIn, _router, 0);
        uint256 received = IERC20Vault(_tokenOut).balanceOf(address(this)) - balBefore;
        require(received >= _amountOutMin, "Slippage");

        emit VaultSwapExecuted(_tokenIn, _tokenOut, _amountIn, amountOut, _ownerFeeAmount);
    }

    function executeVaultSwapMulti(
        address _router,
        address _tokenIn,
        address _tokenOut,
        bytes calldata _path,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _ownerFeeAmount,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router], "Router not approved");
        require(_tokenIn != address(0) && _tokenOut != address(0) && _tokenIn != _tokenOut, "Invalid tokens");
        require(_amountIn > 0 && block.timestamp <= _deadline, "Invalid params");
        _verifyV3Path(_path, _tokenIn, _tokenOut);
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(_botPoolAvailable(_tokenIn) >= (_amountIn + _ownerFeeAmount), "Insufficient bot pool");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            _safeTransferOut(_tokenIn, feeWallet, _ownerFeeAmount);
        }

        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, _amountIn);

        uint256 amountOut = IPancakeV3SwapRouter(_router).exactInput(
            IPancakeV3SwapRouter.ExactInputParams({
                path: _path,
                recipient: address(this),
                deadline: _deadline,
                amountIn: _amountIn,
                amountOutMinimum: _amountOutMin
            })
        );

        _safeApprove(_tokenIn, _router, 0);
        uint256 received = IERC20Vault(_tokenOut).balanceOf(address(this)) - balBefore;
        require(received >= _amountOutMin, "Slippage");

        emit VaultSwapExecuted(_tokenIn, _tokenOut, _amountIn, amountOut, _ownerFeeAmount);
    }

    function executeVaultSwapV2(
        address _router,
        address _tokenIn,
        address _tokenOut,
        address[] calldata _path,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _ownerFeeAmount,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router], "Router not approved");
        require(_tokenIn != address(0) && _tokenOut != address(0) && _tokenIn != _tokenOut, "Invalid tokens");
        require(_path.length >= 2 && _path[0] == _tokenIn && _path[_path.length - 1] == _tokenOut, "Path mismatch");
        require(_amountIn > 0 && block.timestamp <= _deadline, "Invalid amount/deadline");
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(_botPoolAvailable(_tokenIn) >= (_amountIn + _ownerFeeAmount), "Insufficient bot pool");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            _safeTransferOut(_tokenIn, feeWallet, _ownerFeeAmount);
        }

        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, _amountIn);

        IPancakeV2Router(_router).swapExactTokensForTokensSupportingFeeOnTransferTokens(
            _amountIn,
            _amountOutMin,
            _path,
            address(this),
            _deadline
        );

        _safeApprove(_tokenIn, _router, 0);
        uint256 received = IERC20Vault(_tokenOut).balanceOf(address(this)) - balBefore;
        require(received >= _amountOutMin, "Slippage");

        emit VaultSwapExecuted(_tokenIn, _tokenOut, _amountIn, received, _ownerFeeAmount);
    }

    function _prepManualIn(address _user, address _tokenIn, uint256 _amountIn, uint256 _feeBps) internal returns (uint256 swapIn, uint256 inFee) {
        require(userManualBalances[_user][_tokenIn] >= _amountIn, "Insufficient user balance");
        userManualBalances[_user][_tokenIn] -= _amountIn;
        reservedManualTotals[_tokenIn] -= _amountIn;
        inFee = (_tokenIn == address(usdtToken) && _feeBps > 0 && feeWallet != address(0)) ? (_amountIn * _feeBps) / 10000 : 0;
        if (inFee > 0) _safeTransferOut(_tokenIn, feeWallet, inFee);
        swapIn = _amountIn - inFee;
    }

    function _finishManualOut(address _user, address _tokenIn, address _tokenOut, uint256 _amountIn, uint256 _amountOutMin, uint256 _feeBps, uint256 _balBefore, uint256 _inFee) internal {
        uint256 received = IERC20Vault(_tokenOut).balanceOf(address(this)) - _balBefore;
        require(received >= _amountOutMin, "Slippage");
        uint256 ownerFeeUsdt = _inFee;
        if (_tokenIn != address(usdtToken) && _feeBps > 0 && feeWallet != address(0)) {
            uint256 outFee = (received * _feeBps) / 10000;
            received -= outFee;
            _safeTransferOut(_tokenOut, feeWallet, outFee);
            if (_tokenOut == address(usdtToken)) ownerFeeUsdt = outFee;
        }
        userManualBalances[_user][_tokenOut] += received;
        reservedManualTotals[_tokenOut] += received;
        emit ManualSwapExecuted(_user, _tokenIn, _tokenOut, _amountIn, received, ownerFeeUsdt);
    }

    function executeUserManualSwapV3Single(
        address _user,
        address _router,
        address _tokenIn,
        address _tokenOut,
        uint24 _fee,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _feeBps,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_fee == 100 || _fee == 500 || _fee == 2500 || _fee == 10000, "Invalid fee tier");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");

        (uint256 swapIn, uint256 inFee) = _prepManualIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV3SwapRouter(_router).exactInputSingle(
            IPancakeV3SwapRouter.ExactInputSingleParams({
                tokenIn: _tokenIn,
                tokenOut: _tokenOut,
                fee: _fee,
                recipient: address(this),
                deadline: _deadline,
                amountIn: swapIn,
                amountOutMinimum: _amountOutMin,
                sqrtPriceLimitX96: 0
            })
        );
        _safeApprove(_tokenIn, _router, 0);
        _finishManualOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }

    function executeUserManualSwapV3Multi(
        address _user,
        address _router,
        address _tokenIn,
        address _tokenOut,
        bytes calldata _path,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _feeBps,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");
        _verifyV3Path(_path, _tokenIn, _tokenOut);

        (uint256 swapIn, uint256 inFee) = _prepManualIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV3SwapRouter(_router).exactInput(
            IPancakeV3SwapRouter.ExactInputParams({
                path: _path,
                recipient: address(this),
                deadline: _deadline,
                amountIn: swapIn,
                amountOutMinimum: _amountOutMin
            })
        );
        _safeApprove(_tokenIn, _router, 0);
        _finishManualOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }

    function executeUserManualSwapV2(
        address _user,
        address _router,
        address _tokenIn,
        address _tokenOut,
        address[] calldata _path,
        uint256 _amountIn,
        uint256 _amountOutMin,
        uint256 _feeBps,
        uint256 _deadline
    ) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_path.length >= 2 && _path[0] == _tokenIn && _path[_path.length - 1] == _tokenOut, "Path mismatch");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");

        (uint256 swapIn, uint256 inFee) = _prepManualIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV2Router(_router).swapExactTokensForTokensSupportingFeeOnTransferTokens(
            swapIn,
            _amountOutMin,
            _path,
            address(this),
            _deadline
        );
        _safeApprove(_tokenIn, _router, 0);
        _finishManualOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }


    function _prepWalletIn(address _user, address _tokenIn, uint256 _amountIn, uint256 _feeBps) internal returns (uint256 swapIn, uint256 inFee) {
        uint256 balBefore = IERC20Vault(_tokenIn).balanceOf(address(this));
        (bool ok, bytes memory d) = _tokenIn.call(abi.encodeWithSelector(IERC20Vault.transferFrom.selector, _user, address(this), _amountIn));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "Wallet TFF");
        uint256 pulled = IERC20Vault(_tokenIn).balanceOf(address(this)) - balBefore;
        require(pulled > 0, "Zero pulled");
        inFee = (_tokenIn == address(usdtToken) && _feeBps > 0 && feeWallet != address(0)) ? (pulled * _feeBps) / 10000 : 0;
        if (inFee > 0) _safeTransferOut(_tokenIn, feeWallet, inFee);
        swapIn = pulled - inFee;
    }

    function _finishWalletOut(address _user, address _tokenIn, address _tokenOut, uint256 _amountIn, uint256 _amountOutMin, uint256 _feeBps, uint256 _balBefore, uint256 _inFee) internal {
        uint256 received = IERC20Vault(_tokenOut).balanceOf(address(this)) - _balBefore;
        require(received >= _amountOutMin, "Slippage");
        uint256 ownerFeeUsdt = _inFee;
        if (_tokenIn != address(usdtToken) && _feeBps > 0 && feeWallet != address(0)) {
            uint256 outFee = (received * _feeBps) / 10000;
            received -= outFee;
            _safeTransferOut(_tokenOut, feeWallet, outFee);
            if (_tokenOut == address(usdtToken)) ownerFeeUsdt = outFee;
        }
        _safeTransferOut(_tokenOut, _user, received);
        emit ManualSwapExecuted(_user, _tokenIn, _tokenOut, _amountIn, received, ownerFeeUsdt);
    }

    function executeUserWalletSwapV3Single(address _user, address _router, address _tokenIn, address _tokenOut, uint24 _fee, uint256 _amountIn, uint256 _amountOutMin, uint256 _feeBps, uint256 _deadline) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_fee == 100 || _fee == 500 || _fee == 2500 || _fee == 10000, "Invalid fee tier");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");
        (uint256 swapIn, uint256 inFee) = _prepWalletIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV3SwapRouter(_router).exactInputSingle(IPancakeV3SwapRouter.ExactInputSingleParams({tokenIn: _tokenIn, tokenOut: _tokenOut, fee: _fee, recipient: address(this), deadline: _deadline, amountIn: swapIn, amountOutMinimum: _amountOutMin, sqrtPriceLimitX96: 0}));
        _safeApprove(_tokenIn, _router, 0);
        _finishWalletOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }

    function executeUserWalletSwapV3Multi(address _user, address _router, address _tokenIn, address _tokenOut, bytes calldata _path, uint256 _amountIn, uint256 _amountOutMin, uint256 _feeBps, uint256 _deadline) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");
        _verifyV3Path(_path, _tokenIn, _tokenOut);
        (uint256 swapIn, uint256 inFee) = _prepWalletIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV3SwapRouter(_router).exactInput(IPancakeV3SwapRouter.ExactInputParams({path: _path, recipient: address(this), deadline: _deadline, amountIn: swapIn, amountOutMinimum: _amountOutMin}));
        _safeApprove(_tokenIn, _router, 0);
        _finishWalletOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }

    function executeUserWalletSwapV2(address _user, address _router, address _tokenIn, address _tokenOut, address[] calldata _path, uint256 _amountIn, uint256 _amountOutMin, uint256 _feeBps, uint256 _deadline) external onlyAuthorized nonReentrant {
        require(approvedRouters[_router] && whitelistedTokens[_tokenIn] && whitelistedTokens[_tokenOut] && _tokenIn != _tokenOut, "Invalid route");
        require(_path.length >= 2 && _path[0] == _tokenIn && _path[_path.length - 1] == _tokenOut, "Path mismatch");
        require(_amountIn > 0 && block.timestamp <= _deadline && _feeBps <= 300, "Invalid params");
        (uint256 swapIn, uint256 inFee) = _prepWalletIn(_user, _tokenIn, _amountIn, _feeBps);
        uint256 balBefore = IERC20Vault(_tokenOut).balanceOf(address(this));
        _safeApprove(_tokenIn, _router, swapIn);
        IPancakeV2Router(_router).swapExactTokensForTokensSupportingFeeOnTransferTokens(swapIn, _amountOutMin, _path, address(this), _deadline);
        _safeApprove(_tokenIn, _router, 0);
        _finishWalletOut(_user, _tokenIn, _tokenOut, _amountIn, _amountOutMin, _feeBps, balBefore, inFee);
    }

    function withdrawTradingFunds(uint256 _amount) external nonReentrant {
        require(msg.sender == rootOwner, "Only root owner");
        require(_botPoolAvailable(address(usdtToken)) >= _amount, "Insufficient bot pool");
        _safeTransferOut(address(usdtToken), rootOwner, _amount);
        emit FundsReceived(rootOwner, _amount);
    }

    function harvestProfit(address _user, uint256 _profitAmount) external onlyAuthorized nonReentrant {
        require(_botPoolAvailable(address(usdtToken)) >= _profitAmount, "Insufficient vault balance");
        _safeApprove(address(usdtToken), coreContract, _profitAmount);
        IShineCore(coreContract).distributeTradingProfit(_user, _profitAmount);
        emit ProfitHarvested(_user, _profitAmount);
    }

    function getClaimableTradingProfit(address _user, uint256 _totalEarned) external view returns (uint256) {
        if (_totalEarned <= claimedTradingProfit[_user]) {
            return 0;
        }
        return _totalEarned - claimedTradingProfit[_user];
    }

    function claimTradingProfit(uint256 _totalEarned, uint256 _deadline, bytes calldata _signature) external nonReentrant {
        require(block.timestamp <= _deadline, "Expired");
        require(_totalEarned > claimedTradingProfit[msg.sender], "Nothing to claim");
        bytes32 rawHash = keccak256(abi.encodePacked(address(this), block.chainid, msg.sender, _totalEarned, _deadline));
        bytes32 ethSignedHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", rawHash));
        address recovered = recoverSigner(ethSignedHash, _signature);
        require(recovered != address(0) && recovered == profitSigner, "Invalid signature");

        uint256 claimable = _totalEarned - claimedTradingProfit[msg.sender];
        require(_botPoolAvailable(address(usdtToken)) >= claimable, "Insufficient vault balance");

        claimedTradingProfit[msg.sender] = _totalEarned;
        _safeApprove(address(usdtToken), coreContract, claimable);
        IShineCore(coreContract).distributeTradingProfit(msg.sender, claimable);
        emit TradingProfitClaimed(msg.sender, claimable, _totalEarned);
    }

    function claimAllRewards(uint256 _totalUserEarned, uint256 _totalTeamEarned, uint256 _totalGlobalDivCumulative, uint256 _deadline, bytes calldata _signature) external nonReentrant {
        require(block.timestamp <= _deadline, "Expired");

        uint256 userGrossClaimable = _totalUserEarned > claimedTradingProfit[msg.sender] ? _totalUserEarned - claimedTradingProfit[msg.sender] : 0;
        uint256 teamClaimable = _totalTeamEarned > claimedTeamProfit[msg.sender] ? _totalTeamEarned - claimedTeamProfit[msg.sender] : 0;
        uint256 globalSlice = _totalGlobalDivCumulative > depositedGlobalDivFromUser[msg.sender] ? _totalGlobalDivCumulative - depositedGlobalDivFromUser[msg.sender] : 0;

        if (userGrossClaimable > 0 || teamClaimable > 0 || globalSlice > 0) {
            bytes32 rawHash = keccak256(abi.encodePacked(address(this), block.chainid, msg.sender, _totalUserEarned, _totalTeamEarned, _totalGlobalDivCumulative, _deadline));
            bytes32 ethSignedHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", rawHash));
            address recovered = recoverSigner(ethSignedHash, _signature);
            require(recovered != address(0) && recovered == profitSigner, "Invalid signature");
        }

        uint256 globalDivClaimed = 0;
        uint256 pendingGlobal = IShineCore(coreContract).getClaimableGlobalDividend(msg.sender);

        require(userGrossClaimable > 0 || teamClaimable > 0 || pendingGlobal > 0, "Nothing to claim");

        if (userGrossClaimable > 0 || teamClaimable > 0) {
            if (userGrossClaimable > 0) {
                claimedTradingProfit[msg.sender] = _totalUserEarned;
            }
            if (teamClaimable > 0) {
                claimedTeamProfit[msg.sender] = _totalTeamEarned;
            }
            uint256 uAmt = (userGrossClaimable * 80) / 100;
            uint256 oAmt = (userGrossClaimable * 5) / 100;
            uint256 aAmt = (userGrossClaimable * 5) / 100;
            uint256 cAmt = (userGrossClaimable * 5) / 100;
            uint256 maxGlobal = (userGrossClaimable * 5) / 100;
            uint256 actualGlobal = globalSlice <= maxGlobal ? globalSlice : maxGlobal;
            if (actualGlobal > 0) {
                depositedGlobalDivFromUser[msg.sender] += actualGlobal;
            }
            uint256 totalPull = uAmt + oAmt + aAmt + cAmt + actualGlobal + teamClaimable;

            if (totalPull > 0) {
                require(_botPoolAvailable(address(usdtToken)) >= totalPull, "Insufficient vault balance");
                _safeApprove(address(usdtToken), coreContract, totalPull);
                IShineCore(coreContract).distributeTradingSplit(msg.sender, userGrossClaimable, actualGlobal, teamClaimable);
            }
        }

        if (IShineCore(coreContract).getClaimableGlobalDividend(msg.sender) > 0) {
            try IShineCore(coreContract).claimGlobalDividendFor(msg.sender) returns (uint256 claimed) {
                globalDivClaimed = claimed;
            } catch {}
        }

        emit AllRewardsClaimed(msg.sender, userGrossClaimable, teamClaimable, globalDivClaimed);
    }

    function claimBotPrincipal(uint256 _payoutUsdt, uint256 _nonce, uint256 _deadline, bytes calldata _signature) external nonReentrant {
        require(block.timestamp <= _deadline, "Expired");
        require(_payoutUsdt > 0, "Zero payout");
        require(_nonce == principalClaimNonce[msg.sender], "Invalid nonce");

        bytes32 rawHash = keccak256(abi.encodePacked(address(this), block.chainid, msg.sender, _payoutUsdt, _nonce, _deadline, "PRINCIPAL_CLAIM"));
        bytes32 ethSignedHash = keccak256(abi.encodePacked("\x19Ethereum Signed Message:\n32", rawHash));
        address recovered = recoverSigner(ethSignedHash, _signature);
        require(recovered != address(0) && recovered == profitSigner, "Invalid signature");

        require(_botPoolAvailable(address(usdtToken)) >= _payoutUsdt, "Insufficient vault balance");

        principalClaimNonce[msg.sender] = _nonce + 1;
        uint256 releasedCapital = IShineCore(coreContract).resetSlotsForPrincipalClaim(msg.sender);
        require(releasedCapital > 0, "Only V1 base slot active");

        totalPrincipalClaimed[msg.sender] += _payoutUsdt;
        _safeTransferOut(address(usdtToken), msg.sender, _payoutUsdt);

        emit BotPrincipalClaimed(msg.sender, _payoutUsdt, releasedCapital);
    }

    function recoverSigner(bytes32 _ethSignedHash, bytes memory _sig) internal pure returns (address) {
        if (_sig.length != 65) {
            return address(0);
        }
        bytes32 r;
        bytes32 s;
        uint8 v;
        assembly {
            r := mload(add(_sig, 32))
            s := mload(add(_sig, 64))
            v := byte(0, mload(add(_sig, 96)))
        }
        if (uint256(s) > 0x7FFFFFFFFFFFFFFFFFFFFFFFFFFFFFFF5D576E735E5A99F024CE59F427339447) {
            return address(0);
        }
        if (v < 27) {
            v += 27;
        }
        if (v != 27 && v != 28) {
            return address(0);
        }
        return ecrecover(_ethSignedHash, v, r, s);
    }

    function setBotExecutor(address _newExecutor) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_newExecutor != address(0), "Zero address");
        botExecutor = _newExecutor;
    }

    function setProfitSigner(address _newSigner) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_newSigner != address(0), "Zero address");
        profitSigner = _newSigner;
    }

    function setCoreContract(address _newCore) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_newCore != address(0), "Zero address");
        coreContract = _newCore;
    }

    function setFeeWallet(address _newFeeWallet) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_newFeeWallet != address(0), "Zero address");
        feeWallet = _newFeeWallet;
    }

    function setApprovedRouter(address _router, bool _approved) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_router != address(0), "Zero address");
        approvedRouters[_router] = _approved;
    }

    function setWhitelistedToken(address _token, bool _status) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_token != address(0), "Zero address");
        whitelistedTokens[_token] = _status;
    }

    function getManualBalancesBatch(address _user, address[] calldata _tokens) external view returns (uint256[] memory balances) {
        balances = new uint256[](_tokens.length);
        for (uint256 i = 0; i < _tokens.length; i++) {
            balances[i] = userManualBalances[_user][_tokens[i]];
        }
    }
}
