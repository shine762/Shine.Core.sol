pragma solidity ^0.8.20;

interface IERC20 {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
    function allowance(address owner, address spender) external view returns (uint256);
}

interface AggregatorV3Interface {
    function latestRoundData() external view returns (uint80 roundId, int256 answer, uint256 startedAt, uint256 updatedAt, uint80 answeredInRound);
}

contract ShineCore {
    struct Matrix {
        address currentReferrer;
        address[] referrals;
        uint256 reinvestCount;
        bool blocked;
    }

    struct User {
        uint256 id;
        address upline;
        uint256 partnersCount;
        uint256 joinDate;
        bool isRegistered;
        mapping(uint8 => mapping(uint8 => bool)) activeLevels;
        mapping(uint8 => mapping(uint8 => Matrix)) matrices;
    }

    IERC20 public usdtToken;
    IERC20 public shineToken;
    AggregatorV3Interface public bnbPriceFeed;
    uint256 public fallbackBnbUsdPrice = 588 * 1e8;
    uint256 public lastUserId = 1;
    address public rootOwner;
    address private initialDeployer;
    address public tradingVault;
    address public feeWallet;
    address public airdropWallet;
    address public charityWallet;
    address public familySpotWallet;
    address public allahWallet;
    address public friendsWallet;
    address public appMaintenanceWallet;
    uint256 private locked = 1;

    mapping(address => User) public users;
    mapping(uint256 => address) public idToAddress;
    uint256 public globalDividendPool;
    uint256 public accDividendPerC8Share;
    uint256 public totalC8ActiveShares;
    mapping(address => uint256) public userC8Shares;
    mapping(address => uint256) public userC8RewardDebt;
    mapping(address => uint256) public userC8Pending;
    mapping(address => bool) public globalDivShareGranted;
    mapping(address => mapping(uint8 => mapping(uint8 => address[]))) private uplineTeamHolders;
    mapping(address => mapping(uint8 => mapping(uint8 => uint256))) public teamQueueCursor;
    mapping(address => mapping(uint8 => mapping(uint8 => uint256))) public a7EarnedCount;
    mapping(address => bool) public authorizedModules;
    mapping(address => uint256) public userBotPrincipalActive;
    mapping(uint8 => uint8) public programMaxLevels;
    mapping(uint8 => uint8) public programMaxSpots;
    mapping(uint8 => mapping(uint8 => uint256)) public customLevelCosts;
    mapping(uint8 => bool) public programEnabled;

    event Registration(address indexed user, address indexed upline, uint256 userId);
    event Upgrade(address indexed user, uint8 program, uint8 level);
    event NewUserPlace(address indexed user, address indexed referrer, uint8 program, uint8 level, uint8 place);
    event Reinvest(address indexed user, address indexed currentReferrer, address indexed caller, uint8 program, uint8 level);
    event MissedProfit(address indexed receiver, address indexed fromUser, uint8 program, uint8 level, uint256 amount);
    event Distribution(address indexed user, uint256 tradingAmt, uint256 ownerAmt, uint256 up1, uint256 up2, uint256 up3);
    event ProfitDistributed(address indexed user, uint256 userAmt, uint256 uplineAmt, uint256 ownerAmt, uint256 airdropAmt, uint256 charityAmt);
    event AutoBotCompounded(address indexed user, uint8 program, uint8 level, uint256 amount);
    event GlobalPoolDeposited(address indexed fromUser, uint8 program, uint8 level, uint256 amount);
    event GlobalDividendClaimed(address indexed user, uint256 amount);
    event SlotsResetOnPrincipalClaim(address indexed user, uint256 releasedCapital);
    event AuthorizedModuleUpdated(address indexed module, bool status);
    event ProgramConfigured(uint8 indexed program, uint8 maxLevels, uint8 maxSpots);

    modifier nonReentrant() {
        require(locked == 1, "Reentrancy");
        locked = 2;
        _;
        locked = 1;
    }

    constructor() {
        shineToken = IERC20(0x080205bE391Ad86a31F7cc1A947c3c438188ae71);
        if (block.chainid == 56) {
            usdtToken = IERC20(0x55d398326f99059fF775485246999027B3197955);
            bnbPriceFeed = AggregatorV3Interface(0x0567F2323251f0Aab15c8dFb1967E4e8A7D42aeE);
        } else {
            usdtToken = IERC20(0xA4022172e561028ee946837B05CdAE7f0b065e31);
            bnbPriceFeed = AggregatorV3Interface(0x2514895c72f50D8bd4B4F9b1110F0D6bD2c97526);
        }
        initialDeployer = msg.sender;
        rootOwner = 0x1BCb5a7D8a987eADBe7fE63b4746E51Bb5B01138;
        feeWallet = 0x1BCb5a7D8a987eADBe7fE63b4746E51Bb5B01138;
        airdropWallet = 0xb371Dc77B0E8f7f4eFA06925673B3F063B531832;
        charityWallet = 0x546c521EF3d3E5a9fDCB9F1F50981FCb7B6AD0E9;
        familySpotWallet = 0xed1f0A849f5A72C25FF6d630B0850B4De251d2BD;
        allahWallet = 0x5FFDD79e70416c3A71517210Adf263249C1e0b3A;
        friendsWallet = 0xCaE30c09C59812FEb179CD422b292F56fB000Ef7;
        appMaintenanceWallet = 0x9d5e9FE5F0506Ed7141D8c814BE9b051AAC90c7c;

        User storage root = users[rootOwner];
        root.id = 1;
        root.upline = address(0);
        root.isRegistered = true;
        root.joinDate = block.timestamp;
        idToAddress[1] = rootOwner;

        for (uint8 p = 1; p <= 10; p++) {
            programEnabled[p] = true;
            programMaxLevels[p] = 12;
            for (uint8 l = 0; l < 12; l++) {
                users[rootOwner].activeLevels[p][l] = true;
            }
        }
        addC8Share(rootOwner);
    }

    function safeTransfer(IERC20 token, address to, uint256 value) internal {
        (bool success, bytes memory data) = address(token).call(abi.encodeWithSelector(token.transfer.selector, to, value));
        require(success && (data.length == 0 || abi.decode(data, (bool))), "TF");
    }

    function safeTransferFrom(IERC20 token, address from, address to, uint256 value) internal {
        (bool success, bytes memory data) = address(token).call(abi.encodeWithSelector(token.transferFrom.selector, from, to, value));
        require(success && (data.length == 0 || abi.decode(data, (bool))), "TFF");
    }

    function distributeOwnerUsdt(uint256 _amount) internal {
        if (_amount == 0) {
            return;
        }
        uint256 famAmt = (_amount * 1) / 100;
        uint256 allahAmt = (_amount * 1) / 100;
        uint256 friendsAmt = (_amount * 1) / 100;
        uint256 appAmt = (_amount * 2) / 100;
        uint256 ownerRem = _amount - famAmt - allahAmt - friendsAmt - appAmt;

        if (famAmt > 0) {
            safeTransfer(usdtToken, familySpotWallet, famAmt);
        }
        if (allahAmt > 0) {
            safeTransfer(usdtToken, allahWallet, allahAmt);
        }
        if (friendsAmt > 0) {
            safeTransfer(usdtToken, friendsWallet, friendsAmt);
        }
        if (appAmt > 0) {
            safeTransfer(usdtToken, appMaintenanceWallet, appAmt);
        }
        if (ownerRem > 0) {
            safeTransfer(usdtToken, rootOwner, ownerRem);
        }
    }

    function distributeOwnerBnb(uint256 _amount) internal {
        if (_amount == 0 || feeWallet == address(0)) {
            return;
        }
        uint256 famAmt = (_amount * 1) / 100;
        uint256 allahAmt = (_amount * 1) / 100;
        uint256 friendsAmt = (_amount * 1) / 100;
        uint256 appAmt = (_amount * 2) / 100;
        uint256 ownerRem = _amount - famAmt - allahAmt - friendsAmt - appAmt;

        if (famAmt > 0) {
            (bool s1, ) = familySpotWallet.call{value: famAmt}("");
            require(s1, "BNB transfer failed");
        }
        if (allahAmt > 0) {
            (bool s2, ) = allahWallet.call{value: allahAmt}("");
            require(s2, "BNB transfer failed");
        }
        if (friendsAmt > 0) {
            (bool s3, ) = friendsWallet.call{value: friendsAmt}("");
            require(s3, "BNB transfer failed");
        }
        if (appAmt > 0) {
            (bool s4, ) = appMaintenanceWallet.call{value: appAmt}("");
            require(s4, "BNB transfer failed");
        }
        if (ownerRem > 0) {
            (bool s5, ) = feeWallet.call{value: ownerRem}("");
            require(s5, "BNB transfer failed");
        }
    }

    function register(address _upline) external payable nonReentrant {
        require(!users[msg.sender].isRegistered, "Registered");
        require(_upline != msg.sender, "Self upline");
        if (_upline == address(0) || !users[_upline].isRegistered) {
            _upline = rootOwner;
        }

        uint256 cost = getLevelCost(1, 0);
        require(msg.value >= (getServiceFee(1) * 97) / 100, "Low fee");
        safeTransferFrom(usdtToken, msg.sender, address(this), cost);

        lastUserId++;
        User storage u = users[msg.sender];
        u.id = lastUserId;
        u.upline = _upline;
        u.isRegistered = true;
        u.joinDate = block.timestamp;
        idToAddress[lastUserId] = msg.sender;

        users[_upline].partnersCount++;
        u.activeLevels[1][0] = true;
        userBotPrincipalActive[msg.sender] += (cost * 80) / 100;

        emit Registration(msg.sender, _upline, lastUserId);

        registerTeamHolder(msg.sender, 1, 0);
        address freeRef = findFreeReferrer(msg.sender, 1, 0);
        uint8 regPlace = updateMatrix(msg.sender, freeRef, 1, 0, 0);
        distributeFunds(cost, msg.sender, freeRef, 1, 0, regPlace);
        sendAirdropTokens(msg.sender, cost);
        if (msg.value > 0) {
            distributeOwnerBnb(msg.value);
        }
    }

    function buyLevel(uint8 _program, uint8 _level) external payable nonReentrant {
        require(_program >= 1 && (_program <= 10 || programEnabled[_program]), "Invalid program");
        uint8 maxLvls = getMaxLevelForProgram(_program);
        require(_level < maxLvls, "Invalid level");
        require(users[msg.sender].isRegistered, "Register first");
        require(!users[msg.sender].activeLevels[_program][_level], "Active");

        if (_level > 0) {
            require(users[msg.sender].activeLevels[_program][_level - 1], "Unlock previous");
        }

        uint256 cost = getLevelCost(_program, _level);
        require(msg.value >= (getServiceFee(_program) * 97) / 100, "Low fee");
        safeTransferFrom(usdtToken, msg.sender, address(this), cost);

        users[msg.sender].activeLevels[_program][_level] = true;
        userBotPrincipalActive[msg.sender] += (cost * 80) / 100;

        if (_level > 0 && users[msg.sender].matrices[_program][_level - 1].blocked) {
            users[msg.sender].matrices[_program][_level - 1].blocked = false;
        }

        if (_program == 1 && _level == 3) {
            addC8Share(msg.sender);
        }

        registerTeamHolder(msg.sender, _program, _level);

        emit Upgrade(msg.sender, _program, _level);

        address freeReferrer = findFreeReferrer(msg.sender, _program, _level);
        uint8 buyPlace = updateMatrix(msg.sender, freeReferrer, _program, _level, 0);
        distributeFunds(cost, msg.sender, freeReferrer, _program, _level, buyPlace);
        sendAirdropTokens(msg.sender, cost);
        if (msg.value > 0) {
            distributeOwnerBnb(msg.value);
        }
    }

    function sendAirdropTokens(address _recipient, uint256 _usdtCost) internal {
        if (address(shineToken) == address(0) || airdropWallet == address(0) || _usdtCost == 0) {
            return;
        }
        uint256 tokenAmount = (_usdtCost * 80) / 100;
        if (tokenAmount > 0 && shineToken.balanceOf(airdropWallet) >= tokenAmount && shineToken.allowance(airdropWallet, address(this)) >= tokenAmount) {
            uint256 famAmt = (tokenAmount * 1) / 100;
            uint256 allahAmt = (tokenAmount * 1) / 100;
            uint256 rem = tokenAmount - famAmt - allahAmt;
            if (famAmt > 0) {
                address(shineToken).call(abi.encodeWithSelector(shineToken.transferFrom.selector, airdropWallet, familySpotWallet, famAmt));
            }
            if (allahAmt > 0) {
                address(shineToken).call(abi.encodeWithSelector(shineToken.transferFrom.selector, airdropWallet, allahWallet, allahAmt));
            }
            if (rem > 0) {
                address(shineToken).call(abi.encodeWithSelector(shineToken.transferFrom.selector, airdropWallet, _recipient, rem));
            }
        }
    }

    function addC8Share(address _user) internal {
        if (globalDivShareGranted[_user]) {
            return;
        }
        globalDivShareGranted[_user] = true;
        userC8Shares[_user] = 1;
        userC8RewardDebt[_user] = (userC8Shares[_user] * accDividendPerC8Share) / 1e18;
        totalC8ActiveShares += 1;
    }

    function removeC8Share(address _user) internal {
        if (!globalDivShareGranted[_user]) {
            return;
        }
        uint256 shares = userC8Shares[_user];
        if (shares > 0) {
            uint256 accumulated = (shares * accDividendPerC8Share) / 1e18;
            if (accumulated > userC8RewardDebt[_user]) {
                userC8Pending[_user] += (accumulated - userC8RewardDebt[_user]);
            }
            if (totalC8ActiveShares >= shares) {
                totalC8ActiveShares -= shares;
            } else {
                totalC8ActiveShares = 0;
            }
        }
        userC8Shares[_user] = 0;
        userC8RewardDebt[_user] = 0;
        globalDivShareGranted[_user] = false;
    }

    function updateMatrix(address _user, address _referrer, uint8 _program, uint8 _level, uint8 _depth) internal returns (uint8) {
        if (_depth >= 4 || _referrer == address(0)) {
            return 1;
        }
        users[_user].matrices[_program][_level].currentReferrer = _referrer;
        users[_referrer].matrices[_program][_level].referrals.push(_user);

        uint8 maxSpots = getMaxSpots(_program);
        uint8 place = uint8(users[_referrer].matrices[_program][_level].referrals.length);

        emit NewUserPlace(_user, _referrer, _program, _level, place);

        if (place >= maxSpots) {
            reinvest(_referrer, _program, _level, _depth + 1);
        }
        return place;
    }

    function reinvest(address _user, uint8 _program, uint8 _level, uint8 _depth) internal {
        delete users[_user].matrices[_program][_level].referrals;
        users[_user].matrices[_program][_level].reinvestCount++;

        if (_program != 9 && (_level + 1) < getMaxLevelForProgram(_program) && !users[_user].activeLevels[_program][_level + 1] && _user != rootOwner) {
            users[_user].matrices[_program][_level].blocked = true;
        }

        address uplineReferrer = users[_user].matrices[_program][_level].currentReferrer;
        if (uplineReferrer == address(0) || users[uplineReferrer].matrices[_program][_level].blocked) {
            uplineReferrer = findFreeReferrer(_user, _program, _level);
        }

        emit Reinvest(_user, uplineReferrer, msg.sender, _program, _level);

        if (_user != rootOwner && uplineReferrer != address(0) && _depth < 4) {
            updateMatrix(_user, uplineReferrer, _program, _level, _depth);
        }
    }

    function findFreeReferrer(address _user, uint8 _program, uint8 _level) public view returns (address) {
        address upline = users[_user].upline;
        for (uint8 i = 0; i < 3 && upline != address(0); i++) {
            if (users[upline].activeLevels[_program][_level] && !users[upline].matrices[_program][_level].blocked) {
                return upline;
            }
            upline = users[upline].upline;
        }
        return rootOwner;
    }

    function getMaxLevelForProgram(uint8 _program) public view returns (uint8) {
        uint8 configured = programMaxLevels[_program];
        if (configured > 0) {
            return configured;
        }
        if (_program >= 1 && _program <= 10) {
            return 12;
        }
        return 0;
    }

    function getMaxSpots(uint8 _program) public view returns (uint8) {
        uint8 configuredSpots = programMaxSpots[_program];
        if (configuredSpots > 0) {
            return configuredSpots;
        }
        if (_program == 1 || _program == 6 || _program == 7) {
            return 3;
        }
        if (_program == 8) {
            return 5;
        }
        if (_program == 5) {
            return 6;
        }
        if (_program == 9) {
            return 8;
        }
        if (_program == 10) {
            return 10;
        }
        return 4;
    }

    function getLevelCost(uint8 _program, uint8 _level) public view returns (uint256) {
        require(_program >= 1 && (_program <= 10 || programEnabled[_program]), "Invalid program");
        require(_level < getMaxLevelForProgram(_program), "Invalid level");
        uint256 overrideCost = customLevelCosts[_program][_level];
        if (overrideCost > 0) {
            return overrideCost;
        }
        require(_program <= 10 && _level < 12, "Level cost missing");

        if (_program <= 5) {
            uint256 base = uint256(_program - 1) * 120;
            uint256 step = uint256(_level + 1) * 10;
            return (base + step) * 1 ether;
        }

        if (_program == 6) {
            uint16[12] memory p6 = [uint16(620), 640, 660, 680, 700, 720, 740, 770, 800, 830, 860, 900];
            return uint256(p6[_level]) * 1 ether;
        }
        if (_program == 7) {
            return (950 + uint256(_level) * 30) * 1 ether;
        }
        if (_program == 8) {
            return (1300 + uint256(_level) * 20) * 1 ether;
        }
        if (_program == 9) {
            return (1540 + uint256(_level) * 20) * 1 ether;
        }
        return (1780 + uint256(_level) * 20) * 1 ether;
    }

    function getBnbUsdPrice() public view returns (uint256) {
        if (address(bnbPriceFeed) != address(0) && address(bnbPriceFeed).code.length > 0) {
            try bnbPriceFeed.latestRoundData() returns (uint80, int256 answer, uint256, uint256, uint80) {
                if (answer > 0) {
                    return uint256(answer);
                }
            } catch {}
        }
        return fallbackBnbUsdPrice;
    }

    function getServiceFee(uint8 _program) public view returns (uint256) {
        require(_program >= 1 && (_program <= 10 || programEnabled[_program]), "Invalid program");
        uint256 bnbUsd = getBnbUsdPrice();
        return (1 ether * 1e8) / bnbUsd;
    }

    function setFallbackBnbUsdPrice(uint256 _price8Decimals) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_price8Decimals > 0, "Invalid price");
        fallbackBnbUsdPrice = _price8Decimals;
    }

    function setBnbPriceFeed(address _feed) external {
        require(msg.sender == rootOwner, "Only owner");
        bnbPriceFeed = AggregatorV3Interface(_feed);
    }

    function setShineToken(address _token) external {
        require(msg.sender == rootOwner || (initialDeployer != address(0) && msg.sender == initialDeployer), "Only owner");
        shineToken = IERC20(_token);
    }

    function findEligibleUplineFrom(address _start, uint8 _program, uint8 _level, address _buyer, uint256 _amt) internal returns (address) {
        address cur = _start;
        for (uint8 i = 0; i < 6 && cur != address(0); i++) {
            if (cur != _buyer && users[cur].activeLevels[_program][_level] && !users[cur].matrices[_program][_level].blocked) {
                return cur;
            }
            if (cur != _buyer && cur != rootOwner && users[cur].isRegistered) {
                emit MissedProfit(cur, _buyer, _program, _level, _amt);
            }
            cur = users[cur].upline;
        }
        return address(0);
    }

    function registerTeamHolder(address _user, uint8 _program, uint8 _level) internal {
        address cur = users[_user].upline;
        for (uint8 i = 0; i < 3 && cur != address(0); i++) {
            address[] storage team = uplineTeamHolders[cur][_program][_level];
            if (team.length < 250) {
                team.push(_user);
            }
            cur = users[cur].upline;
        }
    }

    function findRoundRobinTeamMember(address _referrer, uint8 _program, uint8 _level, address _buyer) internal returns (address) {
        address[] storage team = uplineTeamHolders[_referrer][_program][_level];
        uint256 len = team.length;
        if (len == 0) {
            return address(0);
        }
        uint256 cursor = teamQueueCursor[_referrer][_program][_level];
        uint256 checks = len > 3 ? 3 : len;
        for (uint256 i = 0; i < checks; i++) {
            uint256 idx = (cursor + i) % len;
            address candidate = team[idx];
            if (candidate != _buyer && users[candidate].activeLevels[_program][_level] && !users[candidate].matrices[_program][_level].blocked) {
                teamQueueCursor[_referrer][_program][_level] = (idx + 1) % len;
                return candidate;
            }
        }
        return address(0);
    }

    function findReverseMagnetMember(address _referrer, uint8 _program, uint8 _level, address _buyer) internal returns (address) {
        address[] storage team = uplineTeamHolders[_referrer][_program][_level];
        uint256 len = team.length;
        if (len == 0) {
            return address(0);
        }
        uint256 checks = len > 25 ? 25 : len;
        address fallbackNewest = address(0);
        for (uint256 i = 0; i < checks; i++) {
            uint256 idx = len - 1 - i;
            address candidate = team[idx];
            if (candidate != _buyer && users[candidate].activeLevels[_program][_level] && !users[candidate].matrices[_program][_level].blocked) {
                if (a7EarnedCount[candidate][_program][_level] == 0) {
                    a7EarnedCount[candidate][_program][_level] = 1;
                    return candidate;
                }
                if (fallbackNewest == address(0)) {
                    fallbackNewest = candidate;
                }
            }
        }
        if (fallbackNewest != address(0)) {
            a7EarnedCount[fallbackNewest][_program][_level] += 1;
        }
        return fallbackNewest;
    }

    function distributeFunds(uint256 _cost, address _user, address _matrixRef, uint8 _program, uint8 _level, uint8 _place) internal {
        uint256 tradingAmt = (_cost * 80) / 100;
        uint256 ownerAmt = (_cost * 10) / 100;
        uint256 up1Amt = (_cost * 5) / 100;
        uint256 up2Amt = (_cost * 3) / 100;
        uint256 up3Amt = (_cost * 2) / 100;

        if (tradingVault != address(0)) {
            safeTransfer(usdtToken, tradingVault, tradingAmt);
        } else {
            ownerAmt += tradingAmt;
        }

        uint8 maxSpots = getMaxSpots(_program);
        address up1Start = users[_user].upline;
        address r1 = address(0);

        if (_program == 6 && _place == 3) {
            address compoundOwner = findEligibleUplineFrom(up1Start, _program, _level, _user, up1Amt);
            if (tradingVault != address(0)) {
                safeTransfer(usdtToken, tradingVault, up1Amt);
                emit AutoBotCompounded(compoundOwner != address(0) ? compoundOwner : rootOwner, _program, _level, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
            r1 = compoundOwner;
        } else if (_program == 8 && _place == 5) {
            if (totalC8ActiveShares > 0) {
                globalDividendPool += up1Amt;
                accDividendPerC8Share += (up1Amt * 1e18) / totalC8ActiveShares;
                emit GlobalPoolDeposited(_user, _program, _level, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
            r1 = up1Start;
        } else if (_program == 7 && (_place == 3 || _place == 4)) {
            r1 = findReverseMagnetMember(_matrixRef, _program, _level, _user);
            if (r1 == address(0)) {
                r1 = findEligibleUplineFrom(up1Start, _program, _level, _user, up1Amt);
            }
            if (r1 != address(0)) {
                safeTransfer(usdtToken, r1, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
        } else if (((_program >= 2 && _program <= 5) || _program == 9 || _program == 10) && _place < maxSpots) {
            uint8 line1Size = _program == 5 ? 3 : _program == 9 ? 4 : _program == 10 ? 5 : 2;
            if (_place <= line1Size) {
                address line1Start = _matrixRef != address(0) ? users[_matrixRef].upline : address(0);
                r1 = findEligibleUplineFrom(line1Start, _program, _level, _user, up1Amt);
            } else {
                r1 = findRoundRobinTeamMember(_matrixRef, _program, _level, _user);
                if (r1 == address(0)) {
                    r1 = findEligibleUplineFrom(up1Start, _program, _level, _user, up1Amt);
                }
            }
            if (r1 != address(0)) {
                safeTransfer(usdtToken, r1, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
        } else if (_place >= maxSpots) {
            address recycleStart = _matrixRef != address(0) ? users[_matrixRef].upline : (up1Start != address(0) ? users[up1Start].upline : address(0));
            r1 = findEligibleUplineFrom(recycleStart, _program, _level, _user, up1Amt);
            if (r1 != address(0)) {
                safeTransfer(usdtToken, r1, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
        } else {
            r1 = findEligibleUplineFrom(up1Start, _program, _level, _user, up1Amt);
            if (r1 != address(0)) {
                safeTransfer(usdtToken, r1, up1Amt);
            } else {
                ownerAmt += up1Amt;
            }
        }

        address up2Start = r1 != address(0) ? users[r1].upline : (up1Start != address(0) ? users[up1Start].upline : address(0));
        address r2 = findEligibleUplineFrom(up2Start, _program, _level, _user, up2Amt);
        if (r2 != address(0)) {
            safeTransfer(usdtToken, r2, up2Amt);
        } else {
            ownerAmt += up2Amt;
        }

        address up3Start = r2 != address(0) ? users[r2].upline : (up2Start != address(0) ? users[up2Start].upline : address(0));
        address r3 = findEligibleUplineFrom(up3Start, _program, _level, _user, up3Amt);
        if (r3 != address(0)) {
            safeTransfer(usdtToken, r3, up3Amt);
        } else {
            ownerAmt += up3Amt;
        }

        distributeOwnerUsdt(ownerAmt);
        emit Distribution(_user, tradingAmt, ownerAmt, up1Amt, up2Amt, up3Amt);
    }

    function distributeTradingProfit(address _user, uint256 _profitAmount) external nonReentrant {
        require(msg.sender == tradingVault || msg.sender == rootOwner, "Unauthorized");
        require(users[_user].isRegistered, "User not registered");
        require(_profitAmount > 0, "Zero profit");

        safeTransferFrom(usdtToken, msg.sender, address(this), _profitAmount);

        uint256 userAmt = (_profitAmount * 80) / 100;
        uint256 ownerAmt = (_profitAmount * 5) / 100;
        uint256 uplineAmt = (_profitAmount * 5) / 100;
        uint256 airdropAmt = (_profitAmount * 5) / 100;
        uint256 charityAmt = (_profitAmount * 5) / 100;

        safeTransfer(usdtToken, _user, userAmt);

        address up1 = users[_user].upline;
        if (up1 != address(0)) {
            safeTransfer(usdtToken, up1, uplineAmt);
        } else {
            ownerAmt += uplineAmt;
        }

        distributeOwnerUsdt(ownerAmt);
        safeTransfer(usdtToken, airdropWallet, airdropAmt);
        safeTransfer(usdtToken, charityWallet, charityAmt);

        emit ProfitDistributed(_user, userAmt, uplineAmt, ownerAmt, airdropAmt, charityAmt);
    }

    function distributeTradingSplit(address _user, uint256 _grossUserProfit, uint256 _globalDivSlice, uint256 _teamProfitAmount) external nonReentrant {
        require(msg.sender == tradingVault || msg.sender == rootOwner, "Unauthorized");
        require(users[_user].isRegistered, "User not registered");
        require(_grossUserProfit > 0 || _teamProfitAmount > 0, "Zero profit");

        uint256 userAmt = (_grossUserProfit * 80) / 100;
        uint256 ownerAmt = (_grossUserProfit * 5) / 100;
        uint256 airdropAmt = (_grossUserProfit * 5) / 100;
        uint256 charityAmt = (_grossUserProfit * 5) / 100;
        uint256 maxGlobal = (_grossUserProfit * 5) / 100;
        uint256 actualGlobal = _globalDivSlice <= maxGlobal ? _globalDivSlice : maxGlobal;

        uint256 totalPull = userAmt + ownerAmt + airdropAmt + charityAmt + actualGlobal + _teamProfitAmount;
        require(totalPull > 0, "Nothing to distribute");
        safeTransferFrom(usdtToken, msg.sender, address(this), totalPull);

        uint256 directUserPayout = userAmt + _teamProfitAmount;
        if (directUserPayout > 0) {
            safeTransfer(usdtToken, _user, directUserPayout);
        }

        if (actualGlobal > 0) {
            if (totalC8ActiveShares > 0) {
                globalDividendPool += actualGlobal;
                accDividendPerC8Share += (actualGlobal * 1e18) / totalC8ActiveShares;
                emit GlobalPoolDeposited(_user, 1, 5, actualGlobal);
            } else {
                ownerAmt += actualGlobal;
            }
        }

        if (ownerAmt > 0) {
            distributeOwnerUsdt(ownerAmt);
        }
        if (airdropAmt > 0) {
            safeTransfer(usdtToken, airdropWallet, airdropAmt);
        }
        if (charityAmt > 0) {
            safeTransfer(usdtToken, charityWallet, charityAmt);
        }

        emit ProfitDistributed(_user, userAmt, _teamProfitAmount, ownerAmt, airdropAmt, charityAmt);
    }

    function resetSlotsForPrincipalClaim(address _user) external nonReentrant returns (uint256 releasedCapital) {
        require(msg.sender == tradingVault, "Only trading vault");
        require(users[_user].isRegistered && _user != rootOwner, "Invalid user");

        for (uint8 p = 1; p <= 32; p++) {
            uint8 maxL = getMaxLevelForProgram(p);
            if (maxL == 0) continue;
            for (uint8 l = 0; l < maxL; l++) {
                if (p == 1 && l == 0) {
                    continue;
                }
                if (users[_user].activeLevels[p][l]) {
                    users[_user].activeLevels[p][l] = false;
                    users[_user].matrices[p][l].blocked = false;
                    if (p == 1 && l == 3) {
                        removeC8Share(_user);
                    }
                    releasedCapital += (getLevelCost(p, l) * 80) / 100;
                }
            }
        }

        uint256 v1Base = (getLevelCost(1, 0) * 80) / 100;
        userBotPrincipalActive[_user] = users[_user].activeLevels[1][0] ? v1Base : 0;

        emit SlotsResetOnPrincipalClaim(_user, releasedCapital);
    }

    function syncModuleSlotActivation(address _user, uint8 _program, uint8 _level) external {
        require(authorizedModules[msg.sender], "Unauthorized module");
        require(users[_user].isRegistered, "User not registered");
        users[_user].activeLevels[_program][_level] = true;
    }

    function setAuthorizedModule(address _module, bool _status) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_module != address(0), "Zero address");
        authorizedModules[_module] = _status;
        emit AuthorizedModuleUpdated(_module, _status);
    }

    function configureProgram(uint8 _program, uint8 _maxLevels, uint8 _maxSpots, uint256[] calldata _costs) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_program >= 1 && _program <= 32 && _maxLevels > 0 && _maxLevels <= 32, "Invalid config");
        require(_maxSpots >= 2 && _costs.length == _maxLevels, "Invalid lengths");
        programEnabled[_program] = true;
        programMaxLevels[_program] = _maxLevels;
        programMaxSpots[_program] = _maxSpots;
        for (uint8 l = 0; l < _maxLevels; l++) {
            require(_costs[l] > 0, "Zero cost");
            customLevelCosts[_program][l] = _costs[l];
            users[rootOwner].activeLevels[_program][l] = true;
        }
        emit ProgramConfigured(_program, _maxLevels, _maxSpots);
    }

    function getMatrixState(address _user, uint8 _program, uint8 _level) external view returns (address currentReferrer, address[] memory referrals, uint256 reinvestCount, bool blocked) {
        Matrix storage m = users[_user].matrices[_program][_level];
        return (m.currentReferrer, m.referrals, m.reinvestCount, m.blocked);
    }

    function isUserLevelActive(address _user, uint8 _program, uint8 _level) external view returns (bool) {
        return users[_user].activeLevels[_program][_level];
    }

    function isGlobalDividendEligible(address _user) public view returns (bool) {
        return users[_user].activeLevels[1][3];
    }

    function getClaimableGlobalDividend(address _user) public view returns (uint256) {
        if (!users[_user].activeLevels[1][3]) {
            return 0;
        }
        uint256 shares = userC8Shares[_user];
        uint256 pending = userC8Pending[_user];
        if (shares > 0) {
            uint256 accumulated = (shares * accDividendPerC8Share) / 1e18;
            if (accumulated > userC8RewardDebt[_user]) {
                pending += (accumulated - userC8RewardDebt[_user]);
            }
        }
        return pending;
    }

    function _claimGlobalDivInternal(address _user) internal returns (uint256) {
        require(users[_user].activeLevels[1][3], "V1 4 slots required");
        uint256 amount = getClaimableGlobalDividend(_user);
        require(amount > 0, "No dividend");
        require(globalDividendPool >= amount, "Pool low");
        userC8Pending[_user] = 0;
        userC8RewardDebt[_user] = (userC8Shares[_user] * accDividendPerC8Share) / 1e18;
        globalDividendPool -= amount;
        safeTransfer(usdtToken, _user, amount);
        emit GlobalDividendClaimed(_user, amount);
        return amount;
    }

    function claimGlobalDividend() external nonReentrant {
        _claimGlobalDivInternal(msg.sender);
    }

    function claimGlobalDividendFor(address _user) external nonReentrant returns (uint256) {
        require(msg.sender == tradingVault, "Unauthorized");
        return _claimGlobalDivInternal(_user);
    }

    function setVaults(address _ownerWallet, address _tradingVault, address _airdropWallet, address _charityWallet, address _feeWallet) external {
        require(msg.sender == rootOwner || (initialDeployer != address(0) && msg.sender == initialDeployer), "Only owner");
        require(_ownerWallet != address(0) && _tradingVault != address(0) && _airdropWallet != address(0) && _charityWallet != address(0) && _feeWallet != address(0), "Zero address");
        rootOwner = _ownerWallet;
        tradingVault = _tradingVault;
        airdropWallet = _airdropWallet;
        charityWallet = _charityWallet;
        feeWallet = _feeWallet;
        initialDeployer = address(0);
    }
}
