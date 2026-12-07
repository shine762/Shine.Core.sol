pragma solidity ^0.8.20;

interface IERC20 {
    function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
    function transfer(address recipient, uint256 amount) external returns (bool);
    function balanceOf(address account) external view returns (uint256);
    function approve(address spender, uint256 amount) external returns (bool);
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
        tradingVault = 0x204e8c521aCa3621DB585829667759433aBb70d3;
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
        require(_program >= 1 && _program <= 10, "Invalid program");
        require(_level < 12, "Invalid level");
        require(users[msg.sender].isRegistered, "Register first");
        require(!users[msg.sender].activeLevels[_program][_level], "Active");

        if (_level > 0) {
            require(users[msg.sender].activeLevels[_program][_level - 1], "Unlock previous");
        }

        uint256 cost = getLevelCost(_program, _level);
        require(msg.value >= (getServiceFee(_program) * 97) / 100, "Low fee");
        safeTransferFrom(usdtToken, msg.sender, address(this), cost);

        users[msg.sender].activeLevels[_program][_level] = true;

        if (_level > 0 && users[msg.sender].matrices[_program][_level - 1].blocked) {
            users[msg.sender].matrices[_program][_level - 1].blocked = false;
        }

        if (_program == 1 && _level == 3) {
            addC8Share(msg.sender);
        }

        registerTeamHolder(msg.sender, _program, _level);

        emit Upgrade(msg.sender, _program, _level);

        address freeReferrer = findFreeReferrer(msg.sender, _program, _level);
        uint8 place = updateMatrix(msg.sender, freeReferrer, _program, _level, 0);
        distributeFunds(cost, msg.sender, freeReferrer, _program, _level, place);

        sendAirdropTokens(msg.sender, cost);
        if (msg.value > 0) {
            distributeOwnerBnb(msg.value);
        }
    }

    function registerTeamHolder(address _user, uint8 _program, uint8 _level) internal {
        address up1 = users[_user].upline;
        if (up1 != address(0) && up1 != _user) {
            uplineTeamHolders[up1][_program][_level].push(_user);
            address up2 = users[up1].upline;
            if (up2 != address(0) && up2 != up1 && up2 != _user) {
                uplineTeamHolders[up2][_program][_level].push(_user);
                address up3 = users[up2].upline;
                if (up3 != address(0) && up3 != up2 && up3 != up1 && up3 != _user) {
                    uplineTeamHolders[up3][_program][_level].push(_user);
                }
            }
        }
    }

    function addC8Share(address _user) internal {
        if (globalDivShareGranted[_user]) {
            return;
        }
        globalDivShareGranted[_user] = true;
        userC8Shares[_user] = 1;
        totalC8ActiveShares += 1;
        userC8RewardDebt[_user] = accDividendPerC8Share / 1e18;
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

        if (_program != 9 && _level < 11 && !users[_user].activeLevels[_program][_level + 1] && _user != rootOwner) {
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

    function getMaxSpots(uint8 _program) public pure returns (uint8) {
        if (_program == 1) return 3;
        if (_program == 2) return 6;
        if (_program == 3) return 14;
        if (_program == 4) return 30;
        if (_program == 5) return 39;
        if (_program == 6) return 4;
        if (_program == 7) return 5;
        if (_program == 8) return 6;
        if (_program == 9) return 8;
        if (_program == 10) return 10;
        return 3;
    }

    function getLevelCost(uint8 _program, uint8 _level) public pure returns (uint256) {
        require(_program >= 1 && _program <= 10, "Invalid program");
        require(_level < 12, "Invalid level");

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
        require(_program >= 1 && _program <= 10, "Invalid program");
        uint256 bnbPrice = getBnbUsdPrice();
        return 1e26 / bnbPrice;
    }

    function setBnbPriceConfig(address _feed, uint256 _fallbackPrice8Dec) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_fallbackPrice8Dec > 0, "Invalid price");
        bnbPriceFeed = AggregatorV3Interface(_feed);
        fallbackBnbUsdPrice = _fallbackPrice8Dec;
    }

    function sendAirdropTokens(address _recipient, uint256 _amount) internal {
        if (address(shineToken) != address(0) && address(shineToken).code.length > 0) {
            try shineToken.balanceOf(address(this)) returns (uint256 contractBal) {
                if (contractBal >= _amount) {
                    (bool ok1, ) = address(shineToken).call(abi.encodeWithSelector(shineToken.transfer.selector, _recipient, _amount));
                    if (!ok1) {}
                } else {
                    uint256 rem = _amount;
                    if (contractBal > 0) {
                        (bool ok2, ) = address(shineToken).call(abi.encodeWithSelector(shineToken.transfer.selector, _recipient, contractBal));
                        if (ok2) {
                            rem = _amount - contractBal;
                        }
                    }
                    if (rem > 0 && airdropWallet != address(0)) {
                        (bool ok3, ) = address(shineToken).call(abi.encodeWithSelector(shineToken.transferFrom.selector, airdropWallet, _recipient, rem));
                        if (!ok3) {}
                    }
                }
            } catch {}
        }
    }

    function setShineToken(address _shineToken) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_shineToken != address(0), "Zero address");
        shineToken = IERC20(_shineToken);
    }

    function setUsdtToken(address _usdtToken) external {
        require(msg.sender == rootOwner, "Only owner");
        require(_usdtToken != address(0), "Zero address");
        usdtToken = IERC20(_usdtToken);
    }

    function findEligibleUplineFrom(address _start, uint8 _program, uint8 _level, address _fromUser, uint256 _amt) internal returns (address) {
        address curr = _start;
        for (uint8 i = 0; i < 3 && curr != address(0); i++) {
            if (users[curr].activeLevels[_program][_level] && !users[curr].matrices[_program][_level].blocked) {
                return curr;
            }
            emit MissedProfit(curr, _fromUser, _program, _level, _amt);
            curr = users[curr].upline;
        }
        return address(0);
    }

    function findRoundRobinTeamMember(address _referrer, uint8 _program, uint8 _level, address _buyer) internal returns (address) {
        address[] storage team = uplineTeamHolders[_referrer][_program][_level];
        uint256 len = team.length;
        if (len == 0) {
            return address(0);
        }
        uint256 cursor = teamQueueCursor[_referrer][_program][_level];
        if (cursor >= len) {
            cursor = 0;
        }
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

        address up2Start = up1Start != address(0) ? users[up1Start].upline : address(0);
        address r2 = findEligibleUplineFrom(up2Start, _program, _level, _user, up2Amt);
        if (r2 != address(0)) {
            safeTransfer(usdtToken, r2, up2Amt);
        } else {
            ownerAmt += up2Amt;
        }

        address up3Start = up2Start != address(0) ? users[up2Start].upline : address(0);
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

interface IShineCore {
    function distributeTradingProfit(address _user, uint256 _profitAmount) external;
    function distributeTradingSplit(address _user, uint256 _grossUserProfit, uint256 _globalDivSlice, uint256 _teamProfitAmount) external;
    function getClaimableGlobalDividend(address _user) external view returns (uint256);
    function claimGlobalDividendFor(address _user) external returns (uint256);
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
    IERC20 public usdtToken;
    address public coreContract;
    address public botExecutor;
    address public profitSigner;
    address public rootOwner;
    address public feeWallet;
    uint256 private locked = 1;
    mapping(address => uint256) public claimedTradingProfit;
    mapping(address => uint256) public claimedTeamProfit;
    mapping(address => uint256) public depositedGlobalDivFromUser;
    mapping(address => bool) public approvedRouters;

    event FundsReceived(address indexed sender, uint256 amount);
    event ProfitHarvested(address indexed user, uint256 profitAmount);
    event TradingProfitClaimed(address indexed user, uint256 amount, uint256 totalClaimed);
    event AllRewardsClaimed(address indexed user, uint256 tradingClaimed, uint256 teamClaimed, uint256 globalDivClaimed);
    event VaultSwapExecuted(address indexed tokenIn, address indexed tokenOut, uint256 amountIn, uint256 amountOut, uint256 ownerFee);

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
        usdtToken = IERC20(_usdtToken);
        coreContract = _coreContract;
        botExecutor = _botExecutor;
        profitSigner = _botExecutor;
        rootOwner = msg.sender;
        feeWallet = 0x1BCb5a7D8a987eADBe7fE63b4746E51Bb5B01138;
        if (block.chainid == 56) {
            approvedRouters[0x1b81D678ffb9C0263b24A97847620C99d213eB14] = true;
            approvedRouters[0x10ED43C718714eb63d5aA57B78B54704E256024E] = true;
        } else if (block.chainid == 97) {
            approvedRouters[0x1b81D678ffb9C0263b24A97847620C99d213eB14] = true;
            approvedRouters[0xD99D1c33F9fC3444f8101754aBC46c52416550D1] = true;
        }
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
        require(_amountIn > 0, "Zero amount");
        require(block.timestamp <= _deadline, "Expired");
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(IERC20(_tokenIn).balanceOf(address(this)) >= (_amountIn + _ownerFeeAmount), "Insufficient vault balance");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            (bool okFee, bytes memory dFee) = _tokenIn.call(abi.encodeWithSelector(IERC20.transfer.selector, feeWallet, _ownerFeeAmount));
            require(okFee && (dFee.length == 0 || abi.decode(dFee, (bool))), "Fee TF");
        }

        uint256 balBefore = IERC20(_tokenOut).balanceOf(address(this));

        (bool okReset, bytes memory dReset) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okReset && (dReset.length == 0 || abi.decode(dReset, (bool))), "AP0");
        (bool okApp, bytes memory dApp) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, _amountIn));
        require(okApp && (dApp.length == 0 || abi.decode(dApp, (bool))), "AP");

        IPancakeV3SwapRouter.ExactInputSingleParams memory params = IPancakeV3SwapRouter.ExactInputSingleParams({
            tokenIn: _tokenIn,
            tokenOut: _tokenOut,
            fee: _fee,
            recipient: address(this),
            deadline: _deadline,
            amountIn: _amountIn,
            amountOutMinimum: _amountOutMin,
            sqrtPriceLimitX96: 0
        });
        uint256 amountOut = IPancakeV3SwapRouter(_router).exactInputSingle(params);

        (bool okZero, bytes memory dZero) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okZero && (dZero.length == 0 || abi.decode(dZero, (bool))), "APZ");

        uint256 received = IERC20(_tokenOut).balanceOf(address(this)) - balBefore;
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
        require(_path.length >= 43, "Invalid path");
        require(_amountIn > 0, "Zero amount");
        require(block.timestamp <= _deadline, "Expired");
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(IERC20(_tokenIn).balanceOf(address(this)) >= (_amountIn + _ownerFeeAmount), "Insufficient vault balance");

        address pathStart;
        address pathEnd;
        uint256 pathLen = _path.length;
        assembly {
            pathStart := shr(96, calldataload(_path.offset))
            pathEnd := shr(96, calldataload(add(_path.offset, sub(pathLen, 20))))
        }
        require(pathStart == _tokenIn && pathEnd == _tokenOut, "Path mismatch");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            (bool okFee, bytes memory dFee) = _tokenIn.call(abi.encodeWithSelector(IERC20.transfer.selector, feeWallet, _ownerFeeAmount));
            require(okFee && (dFee.length == 0 || abi.decode(dFee, (bool))), "Fee TF");
        }

        uint256 balBefore = IERC20(_tokenOut).balanceOf(address(this));

        (bool okReset, bytes memory dReset) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okReset && (dReset.length == 0 || abi.decode(dReset, (bool))), "AP0");
        (bool okApp, bytes memory dApp) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, _amountIn));
        require(okApp && (dApp.length == 0 || abi.decode(dApp, (bool))), "AP");

        IPancakeV3SwapRouter.ExactInputParams memory params = IPancakeV3SwapRouter.ExactInputParams({
            path: _path,
            recipient: address(this),
            deadline: _deadline,
            amountIn: _amountIn,
            amountOutMinimum: _amountOutMin
        });
        uint256 amountOut = IPancakeV3SwapRouter(_router).exactInput(params);

        (bool okZero, bytes memory dZero) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okZero && (dZero.length == 0 || abi.decode(dZero, (bool))), "APZ");

        uint256 received = IERC20(_tokenOut).balanceOf(address(this)) - balBefore;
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
        require(_path.length >= 2, "Invalid path");
        require(_path[0] == _tokenIn && _path[_path.length - 1] == _tokenOut, "Path mismatch");
        require(_amountIn > 0, "Zero amount");
        require(block.timestamp <= _deadline, "Expired");
        require(_ownerFeeAmount <= (_amountIn * 5) / 100, "Fee too high");
        require(IERC20(_tokenIn).balanceOf(address(this)) >= (_amountIn + _ownerFeeAmount), "Insufficient vault balance");

        if (_ownerFeeAmount > 0 && feeWallet != address(0)) {
            (bool okFee, bytes memory dFee) = _tokenIn.call(abi.encodeWithSelector(IERC20.transfer.selector, feeWallet, _ownerFeeAmount));
            require(okFee && (dFee.length == 0 || abi.decode(dFee, (bool))), "Fee TF");
        }

        uint256 balBefore = IERC20(_tokenOut).balanceOf(address(this));

        (bool okReset, bytes memory dReset) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okReset && (dReset.length == 0 || abi.decode(dReset, (bool))), "AP0");
        (bool okApp, bytes memory dApp) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, _amountIn));
        require(okApp && (dApp.length == 0 || abi.decode(dApp, (bool))), "AP");

        IPancakeV2Router(_router).swapExactTokensForTokensSupportingFeeOnTransferTokens(
            _amountIn,
            _amountOutMin,
            _path,
            address(this),
            _deadline
        );

        (bool okZero, bytes memory dZero) = _tokenIn.call(abi.encodeWithSelector(IERC20.approve.selector, _router, 0));
        require(okZero && (dZero.length == 0 || abi.decode(dZero, (bool))), "APZ");

        uint256 received = IERC20(_tokenOut).balanceOf(address(this)) - balBefore;
        require(received >= _amountOutMin, "Slippage");

        emit VaultSwapExecuted(_tokenIn, _tokenOut, _amountIn, received, _ownerFeeAmount);
    }

    function withdrawTradingFunds(uint256 _amount) external nonReentrant {
        require(msg.sender == rootOwner, "Only root owner");
        require(usdtToken.balanceOf(address(this)) >= _amount, "Insufficient vault balance");
        (bool success, bytes memory data) = address(usdtToken).call(abi.encodeWithSelector(usdtToken.transfer.selector, rootOwner, _amount));
        require(success && (data.length == 0 || abi.decode(data, (bool))), "TF");
        emit FundsReceived(rootOwner, _amount);
    }

    function harvestProfit(address _user, uint256 _profitAmount) external onlyAuthorized nonReentrant {
        require(usdtToken.balanceOf(address(this)) >= _profitAmount, "Insufficient vault balance");
        (bool ok, bytes memory d) = address(usdtToken).call(abi.encodeWithSelector(usdtToken.approve.selector, coreContract, _profitAmount));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "AP");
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
        require(usdtToken.balanceOf(address(this)) >= claimable, "Insufficient vault balance");

        claimedTradingProfit[msg.sender] = _totalEarned;
        (bool ok, bytes memory d) = address(usdtToken).call(abi.encodeWithSelector(usdtToken.approve.selector, coreContract, claimable));
        require(ok && (d.length == 0 || abi.decode(d, (bool))), "AP");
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
                require(usdtToken.balanceOf(address(this)) >= totalPull, "Insufficient vault balance");
                (bool ok, bytes memory d) = address(usdtToken).call(abi.encodeWithSelector(usdtToken.approve.selector, coreContract, totalPull));
                require(ok && (d.length == 0 || abi.decode(d, (bool))), "AP");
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
}
