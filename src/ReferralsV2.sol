// SPDX-License-Identifier: MIT
pragma solidity 0.8.28;

import {IERC20} from "@openzeppelin/contracts/token/ERC20/IERC20.sol";
import {SafeERC20} from "openzeppelin-contracts/contracts/token/ERC20/utils/SafeERC20.sol";
import {Initializable} from "openzeppelin-contracts-upgradeable/contracts/proxy/utils/Initializable.sol";
import {UUPSUpgradeable} from "openzeppelin-contracts-upgradeable/contracts/proxy/utils/UUPSUpgradeable.sol";

import {Ownable} from "./Ownable.sol";

import {IReferralsV2} from "./interfaces/IReferralsV2.sol";

contract ReferralsV2 is IReferralsV2, Ownable, Initializable, UUPSUpgradeable {
    using SafeERC20 for IERC20;

    uint256 internal constant _BPS_DENOMINATOR = 10_000;
    uint256 internal constant _MIN_CODE_LENGTH = 3;
    uint256 internal constant _MAX_CODE_LENGTH = 15;

    // keccak256(abi.encode(uint256(keccak256("referrals.v2.storage")) - 1)) & ~bytes32(uint256(0xff));
    bytes32 internal constant _REFERRALS_V2_STORAGE_LOCATION =
        0x7ef7e8cba258fc5a235b5565939b41ca672ee9c0276596331fa9edaea1912400;

    IERC20 internal immutable _BASE_ASSET;

    /// @custom:storage-location erc7201:referrals.v2.storage
    struct ReferralsV2Storage {
        mapping(address => uint256) volume;
        mapping(address => string) referrerCodes;
        mapping(string => address) codeReferrers;
        mapping(address => address) refereeReferrers;
        mapping(address => uint256) rebates;
        mapping(string => Split) codeSplits;
        uint256 unlockThreshold;
        uint256 baseReferrerBps;
        uint256 baseRefereeBps;
    }

    function _getStorage() internal pure returns (ReferralsV2Storage storage $) {
        assembly {
            $.slot := _REFERRALS_V2_STORAGE_LOCATION
        }
    }

    constructor(address globalStorage_) Ownable(globalStorage_) {
        _BASE_ASSET = IERC20(_GLOBAL_STORAGE.baseAsset());
        _disableInitializers();
    }

    function initialize() external initializer {
        __UUPSUpgradeable_init();
    }

    function unlockThreshold() external view override returns (uint256) {
        return _getStorage().unlockThreshold;
    }

    function baseReferrerBps() external view override returns (uint256) {
        return _getStorage().baseReferrerBps;
    }

    function baseRefereeBps() external view override returns (uint256) {
        return _getStorage().baseRefereeBps;
    }

    function minCodeLength() external pure override returns (uint256) {
        return _MIN_CODE_LENGTH;
    }

    function maxCodeLength() external pure override returns (uint256) {
        return _MAX_CODE_LENGTH;
    }

    function getReferrerFromCode(string calldata referralCode_) external view override returns (address) {
        return _getStorage().codeReferrers[_toLower(referralCode_)];
    }

    function getReferrerFromUser(address user_) external view override returns (address) {
        return _getStorage().refereeReferrers[user_];
    }

    function getCodeFromUser(address user_) external view override returns (string memory) {
        ReferralsV2Storage storage $ = _getStorage();
        return $.referrerCodes[$.refereeReferrers[user_]];
    }

    function getCodeFromReferrer(address referrer_) external view override returns (string memory) {
        return _getStorage().referrerCodes[referrer_];
    }

    function isReferrer(address referrer_) public view override returns (bool) {
        return bytes(_getStorage().referrerCodes[referrer_]).length > 0;
    }

    function isJoined(address user_) external view override returns (bool) {
        return _getStorage().refereeReferrers[user_] != address(0);
    }

    function isValidCode(string calldata referralCode_) external view override returns (bool) {
        return _getStorage().codeReferrers[_toLower(referralCode_)] != address(0);
    }

    function getRebate(address user_) external view override returns (uint256) {
        return _getStorage().rebates[user_];
    }

    function getVolume(address user_) external view override returns (uint256) {
        return _getStorage().volume[user_];
    }

    function getSplit(string calldata referralCode_) external view override returns (Split memory) {
        return _getStorage().codeSplits[_toLower(referralCode_)];
    }

    function recordVolume(address user_, uint256 notional_) external override {
        if (!_GLOBAL_STORAGE.factory().ltExists(msg.sender)) revert NotLeveragedToken();
        _getStorage().volume[user_] += notional_;
        emit RecordVolume(msg.sender, user_, notional_);
    }

    function donateRebates(address user_, uint256 feeAmount_) external override returns (uint256) {
        if (!_GLOBAL_STORAGE.factory().ltExists(msg.sender)) revert NotLeveragedToken();
        ReferralsV2Storage storage $ = _getStorage();
        address referrer_ = $.refereeReferrers[user_];
        if (referrer_ == address(0)) return 0;
        string memory code_ = $.referrerCodes[referrer_];
        if (bytes(code_).length == 0) return 0;
        (uint256 referrerBps_, uint256 refereeBps_) = _splitBps($, code_);
        uint256 referrerRebate_ = feeAmount_ * referrerBps_ / _BPS_DENOMINATOR;
        uint256 refereeRebate_ = feeAmount_ * refereeBps_ / _BPS_DENOMINATOR;
        uint256 totalRebate_ = referrerRebate_ + refereeRebate_;
        if (totalRebate_ == 0) return 0;
        _BASE_ASSET.safeTransferFrom(msg.sender, address(this), totalRebate_);
        $.rebates[referrer_] += referrerRebate_;
        $.rebates[user_] += refereeRebate_;
        emit DonateRebate(msg.sender, user_, feeAmount_, referrerRebate_, refereeRebate_);
        return totalRebate_;
    }

    function generateCode(string calldata referralCode_) external override {
        ReferralsV2Storage storage $ = _getStorage();
        if ($.unlockThreshold == 0 || $.volume[msg.sender] < $.unlockThreshold) revert VolumeThresholdNotMet();
        if (bytes($.referrerCodes[msg.sender]).length != 0) revert UserAlreadyReferrer();
        string memory norm_ = _normalizeAndValidate(referralCode_);
        if ($.codeReferrers[norm_] != address(0)) revert CodeAlreadyExists();
        $.referrerCodes[msg.sender] = norm_;
        $.codeReferrers[norm_] = msg.sender;
        emit GenerateCode(msg.sender, norm_);
    }

    function joinWithReferral(string calldata referralCode_) external override {
        _joinWithReferral(msg.sender, referralCode_);
    }

    function joinWithReferralFor(address user_, string calldata referralCode_) external override {
        if (!_GLOBAL_STORAGE.factory().ltExists(msg.sender)) revert NotLeveragedToken();
        if (_isBound(_getStorage(), user_)) return;
        _joinWithReferral(user_, referralCode_);
    }

    function claimRebates(address user_) external override {
        ReferralsV2Storage storage $ = _getStorage();
        uint256 rebate_ = $.rebates[user_];
        if (rebate_ == 0) revert NoRebate();
        delete $.rebates[user_];
        _BASE_ASSET.safeTransfer(user_, rebate_);
        emit ClaimRebate(msg.sender, user_, rebate_);
    }

    function setAffiliate(string calldata referralCode_, uint16 referrerBps_, uint16 refereeBps_)
        external
        override
        onlyOwner
    {
        ReferralsV2Storage storage $ = _getStorage();
        string memory norm_ = _toLower(referralCode_);
        if ($.codeReferrers[norm_] == address(0)) revert CodeDoesNotExist();
        if (uint256(referrerBps_) + refereeBps_ > _BPS_DENOMINATOR) revert InvalidSplit();
        $.codeSplits[norm_] = Split({referrerBps: referrerBps_, refereeBps: refereeBps_, isAffiliate: true});
        emit SetAffiliate(norm_, referrerBps_, refereeBps_);
    }

    function removeAffiliate(string calldata referralCode_) external override onlyOwner {
        ReferralsV2Storage storage $ = _getStorage();
        string memory norm_ = _toLower(referralCode_);
        if (!$.codeSplits[norm_].isAffiliate) revert NotAffiliate();
        delete $.codeSplits[norm_];
        emit RemoveAffiliate(norm_);
    }

    function revokeCode(string calldata referralCode_) external override onlyOwner {
        ReferralsV2Storage storage $ = _getStorage();
        string memory norm_ = _toLower(referralCode_);
        address referrer_ = $.codeReferrers[norm_];
        if (referrer_ == address(0)) revert CodeDoesNotExist();
        delete $.referrerCodes[referrer_];
        delete $.codeReferrers[norm_];
        delete $.codeSplits[norm_];
        emit RevokeCode(referrer_, norm_);
    }

    function setHistoricVolume(address[] calldata users_, uint256[] calldata vols_) external override onlyOwner {
        if (users_.length != vols_.length) revert LengthMismatch();
        ReferralsV2Storage storage $ = _getStorage();
        for (uint256 i; i < users_.length; i++) {
            $.volume[users_[i]] += vols_[i];
            emit SetHistoricVolume(users_[i], vols_[i]);
        }
    }

    function migrateReferrer(string calldata referralCode_, address referrer_, uint16 referrerBps_, uint16 refereeBps_)
        external
        override
        onlyOwner
    {
        _migrateReferrer(referralCode_, referrer_, referrerBps_, refereeBps_);
    }

    function migrateReferrers(
        string[] calldata referralCodes_,
        address[] calldata referrers_,
        uint16[] calldata referrerBps_,
        uint16[] calldata refereeBps_
    ) external override onlyOwner {
        uint256 length_ = referralCodes_.length;
        if (referrers_.length != length_ || referrerBps_.length != length_ || refereeBps_.length != length_) {
            revert LengthMismatch();
        }
        ReferralsV2Storage storage $ = _getStorage();
        for (uint256 i; i < length_; i++) {
            if (referrers_[i] == address(0)) revert InvalidReferrer();
            if (uint256(referrerBps_[i]) + refereeBps_[i] > _BPS_DENOMINATOR) revert InvalidSplit();
            string memory norm_ = _toLower(referralCodes_[i]);
            if (bytes(norm_).length == 0) revert InvalidReferralCode();
            if ($.codeReferrers[norm_] != address(0) || bytes($.referrerCodes[referrers_[i]]).length != 0) {
                continue;
            }
            _migrateReferrer(referralCodes_[i], referrers_[i], referrerBps_[i], refereeBps_[i]);
        }
    }

    function migrateBinding(address referee_, address referrer_) external override onlyOwner {
        _migrateBinding(referee_, referrer_);
    }

    function migrateBindings(address[] calldata referees_, address[] calldata referrers_) external override onlyOwner {
        if (referees_.length != referrers_.length) revert LengthMismatch();
        for (uint256 i; i < referees_.length; i++) {
            _migrateBinding(referees_[i], referrers_[i]);
        }
    }

    function setUnlockThreshold(uint256 unlockThreshold_) external override onlyOwner {
        ReferralsV2Storage storage $ = _getStorage();
        emit SetUnlockThreshold($.unlockThreshold, unlockThreshold_);
        $.unlockThreshold = unlockThreshold_;
    }

    function setBaseReferrerBps(uint256 baseReferrerBps_) external override onlyOwner {
        ReferralsV2Storage storage $ = _getStorage();
        if (baseReferrerBps_ + $.baseRefereeBps > _BPS_DENOMINATOR) revert InvalidSplit();
        emit SetBaseReferrerBps($.baseReferrerBps, baseReferrerBps_);
        $.baseReferrerBps = baseReferrerBps_;
    }

    function setBaseRefereeBps(uint256 baseRefereeBps_) external override onlyOwner {
        ReferralsV2Storage storage $ = _getStorage();
        if ($.baseReferrerBps + baseRefereeBps_ > _BPS_DENOMINATOR) revert InvalidSplit();
        emit SetBaseRefereeBps($.baseRefereeBps, baseRefereeBps_);
        $.baseRefereeBps = baseRefereeBps_;
    }

    function _authorizeUpgrade(address) internal override onlyOwner {}

    function _joinWithReferral(address user_, string calldata referralCode_) internal {
        ReferralsV2Storage storage $ = _getStorage();
        if ($.unlockThreshold == 0) revert VolumeThresholdNotMet();
        if (_isBound($, user_)) revert UserAlreadyJoined();
        string memory norm_ = _toLower(referralCode_);
        address referrer_ = $.codeReferrers[norm_];
        if (referrer_ == address(0)) revert InvalidReferralCode();
        if (referrer_ == user_) revert CannotReferSelf();
        $.refereeReferrers[user_] = referrer_;
        emit JoinWithReferral(user_, referrer_, norm_);
    }

    // Allow rebinding only once the current referrer's code has been revoked (matches legacy v1 semantics).
    function _isBound(ReferralsV2Storage storage $, address user_) internal view returns (bool) {
        address referrer_ = $.refereeReferrers[user_];
        return referrer_ != address(0) && bytes($.referrerCodes[referrer_]).length != 0;
    }

    function _migrateReferrer(string calldata referralCode_, address referrer_, uint16 referrerBps_, uint16 refereeBps_)
        internal
    {
        if (referrer_ == address(0)) revert InvalidReferrer();
        if (uint256(referrerBps_) + refereeBps_ > _BPS_DENOMINATOR) revert InvalidSplit();
        ReferralsV2Storage storage $ = _getStorage();
        string memory norm_ = _normalizeAndValidate(referralCode_);
        address existing_ = $.codeReferrers[norm_];
        if (existing_ != address(0)) {
            delete $.referrerCodes[existing_];
            emit RevokeCode(existing_, norm_);
        }
        if (bytes($.referrerCodes[referrer_]).length != 0) revert ReferrerHasCode();
        $.referrerCodes[referrer_] = norm_;
        $.codeReferrers[norm_] = referrer_;
        $.codeSplits[norm_] = Split({referrerBps: referrerBps_, refereeBps: refereeBps_, isAffiliate: true});
        emit MigrateReferrer(referrer_, norm_, referrerBps_, refereeBps_);
    }

    function _migrateBinding(address referee_, address referrer_) internal {
        if (referee_ == address(0)) revert InvalidReferrer();
        if (referrer_ == address(0)) revert InvalidReferrer();
        if (referrer_ == referee_) revert CannotReferSelf();
        ReferralsV2Storage storage $ = _getStorage();
        if ($.refereeReferrers[referee_] != address(0)) revert UserAlreadyJoined();
        string memory norm_ = $.referrerCodes[referrer_];
        if (bytes(norm_).length == 0) revert CodeDoesNotExist();
        $.refereeReferrers[referee_] = referrer_;
        emit MigrateBinding(referee_, referrer_, norm_);
    }

    function _splitBps(ReferralsV2Storage storage $, string memory code_)
        internal
        view
        returns (uint256 referrerBps_, uint256 refereeBps_)
    {
        Split memory split_ = $.codeSplits[code_];
        if (split_.isAffiliate) return (split_.referrerBps, split_.refereeBps);
        return ($.baseReferrerBps, $.baseRefereeBps);
    }

    function _normalizeAndValidate(string calldata code_) internal pure returns (string memory) {
        bytes memory input_ = bytes(code_);
        uint256 length_ = input_.length;
        if (length_ < _MIN_CODE_LENGTH || length_ > _MAX_CODE_LENGTH) revert InvalidCodeLength();
        bytes memory output_ = new bytes(length_);
        for (uint256 i; i < length_; i++) {
            bytes1 char_ = input_[i];
            if (char_ >= 0x41 && char_ <= 0x5A) char_ = bytes1(uint8(char_) + 32);
            bool isLower_ = char_ >= 0x61 && char_ <= 0x7A;
            bool isDigit_ = char_ >= 0x30 && char_ <= 0x39;
            if (!isLower_ && !isDigit_) revert InvalidCodeChar();
            output_[i] = char_;
        }
        return string(output_);
    }

    function _toLower(string memory code_) internal pure returns (string memory) {
        bytes memory input_ = bytes(code_);
        for (uint256 i; i < input_.length; i++) {
            bytes1 char_ = input_[i];
            if (char_ >= 0x41 && char_ <= 0x5A) input_[i] = bytes1(uint8(char_) + 32);
        }
        return string(input_);
    }
}
