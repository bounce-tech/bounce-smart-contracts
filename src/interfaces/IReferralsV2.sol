// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

interface IReferralsV2 {
    struct Split {
        uint16 referrerBps;
        uint16 refereeBps;
        bool isAffiliate;
    }

    error NoRebate();
    error InvalidReferralCode();
    error InvalidReferrer();
    error InvalidCodeLength();
    error InvalidCodeChar();
    error CodeAlreadyExists();
    error CodeDoesNotExist();
    error NotAffiliate();
    error UserAlreadyReferrer();
    error ReferrerHasCode();
    error UserAlreadyJoined();
    error CannotReferSelf();
    error VolumeThresholdNotMet();
    error InvalidSplit();
    error NotLeveragedToken();
    error LengthMismatch();

    event RecordVolume(address indexed leveragedToken, address indexed user, uint256 notional);
    event SetHistoricVolume(address indexed user, uint256 amount);
    event GenerateCode(address indexed referrer, string code);
    event JoinWithReferral(address indexed referee, address indexed referrer, string code);
    event DonateRebate(
        address indexed sender, address indexed to, uint256 feeAmount, uint256 referrerRebate, uint256 refereeRebate
    );
    event ClaimRebate(address indexed sender, address indexed to, uint256 rebate);
    event SetAffiliate(string code, uint16 referrerBps, uint16 refereeBps);
    event RemoveAffiliate(string code);
    event RevokeCode(address indexed referrer, string code);
    event MigrateReferrer(address indexed referrer, string code, uint16 referrerBps, uint16 refereeBps);
    event MigrateBinding(address indexed referee, address indexed referrer, string code);
    event SetUnlockThreshold(uint256 previousThreshold, uint256 newThreshold);
    event SetBaseReferrerBps(uint256 previousBps, uint256 newBps);
    event SetBaseRefereeBps(uint256 previousBps, uint256 newBps);
    function unlockThreshold() external view returns (uint256);

    function baseReferrerBps() external view returns (uint256);

    function baseRefereeBps() external view returns (uint256);

    function minCodeLength() external view returns (uint256);

    function maxCodeLength() external view returns (uint256);

    function getReferrerFromCode(string calldata referralCode_) external view returns (address);

    function getCodeFromReferrer(address referrer_) external view returns (string memory);

    function getReferrerFromUser(address user_) external view returns (address);

    function getCodeFromUser(address user_) external view returns (string memory);

    function isReferrer(address referrer_) external view returns (bool);

    function isJoined(address user_) external view returns (bool);

    function isValidCode(string calldata referralCode_) external view returns (bool);

    function getRebate(address user_) external view returns (uint256);

    function getVolume(address user_) external view returns (uint256);

    function getSplit(string calldata referralCode_) external view returns (Split memory);

    function recordVolume(address user_, uint256 notional_) external;

    function donateRebates(address user_, uint256 feeAmount_) external returns (uint256);

    function generateCode(string calldata referralCode_) external;

    function joinWithReferral(string calldata referralCode_) external;

    function joinWithReferralFor(address user_, string calldata referralCode_) external;

    function claimRebates(address user_) external;

    function setAffiliate(string calldata referralCode_, uint16 referrerBps_, uint16 refereeBps_) external;

    function removeAffiliate(string calldata referralCode_) external;

    function revokeCode(string calldata referralCode_) external;

    function setHistoricVolume(address[] calldata users_, uint256[] calldata vols_) external;

    function migrateReferrer(string calldata referralCode_, address referrer_, uint16 referrerBps_, uint16 refereeBps_)
        external;

    function migrateReferrers(
        string[] calldata referralCodes_,
        address[] calldata referrers_,
        uint16[] calldata referrerBps_,
        uint16[] calldata refereeBps_
    ) external;

    function migrateBinding(address referee_, address referrer_) external;

    function migrateBindings(address[] calldata referees_, address[] calldata referrers_) external;

    function setUnlockThreshold(uint256 unlockThreshold_) external;

    function setBaseReferrerBps(uint256 baseReferrerBps_) external;

    function setBaseRefereeBps(uint256 baseRefereeBps_) external;
}
