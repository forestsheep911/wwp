// Run from macOS with an available simulator name or UUID. No live accounts required.
import { dualAudioSample, hourSample, multiAudioSample } from "../native-tests/audio-fixture.mjs";
import { showcase } from "../native-tests/showcase.mjs";
import { createServer, ServerResponse } from "node:http";
import { randomUUID } from "node:crypto";
import { execFileSync, spawn } from "node:child_process";
import { fileURLToPath } from "node:url";
import { readFileSync, statSync } from "node:fs";

const nativePlaybackGrants = [];
const nativePlaybackDiagnostics = [];
const validPlaybackSession = value => typeof value === "string" &&
  /^[a-f0-9]{8}-[a-f0-9]{4}-4[a-f0-9]{3}-[89ab][a-f0-9]{3}-[a-f0-9]{12}$/i.test(value);
const pauseBuffer = process.env.WWP_ANDROID_BUFFER === "pause";
const androidBuffer = pauseBuffer || process.env.WWP_ANDROID_BUFFER === "1";
const holdCheck = ["--direct-check", "--mac-stream"].includes(process.argv[2]);
const grantHoldDate = holdCheck && process.argv.includes("--hold-date");
const grantHoldMissing = holdCheck && process.argv.includes("--hold-missing");
const grantHold = grantHoldMissing || grantHoldDate || (holdCheck && process.argv.includes("--hold-seconds"));
const androidGrantDisconnect = process.argv[2] === "--direct-check" && process.argv.includes("--grant-disconnect");
const androidRepeatDisconnect = androidGrantDisconnect && process.argv.includes("--repeat-disconnect");
const macGrantDisconnect = process.argv[2] === "--mac-stream" && process.argv.includes("--grant-disconnect");
const macBuffer = process.argv[2] === "--mac-stream" && process.argv.includes("--buffer");
const cancelReconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testCancelReconnect");
const replaceReconnect = cancelReconnect && process.env.TEST_RUNNER_WWP_MINI_RECONNECT === "replace";
const reconnect = cancelReconnect || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testHiddenReconnect") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testManualReconnect");
const leaveFailure = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLockedBufferReturn");
const dockServiceDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockServiceDelay");
const dockMissingRetryAfter = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockMissingRetryAfter");
const dockPendingPause = ["testHistoryPendingPauseRetry", "testDockPendingPauseRetry", "testDockUndoPendingPauseRetry"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const dockDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testHistoryPlayingRetry") || dockPendingPause || dockMissingRetryAfter || dockServiceDelay || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockRateLimit");
const dockRetryDisconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockRetryDisconnect");
const dockReplaceRetry = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockReplaceRetry");
const dockRestartRetry = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockRestartRetry");
const dockCancelRetry = dockRestartRetry || dockReplaceRetry || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockCancelRetry");
const lockedFailure = dockCancelRetry || dockRetryDisconnect || dockDelay || leaveFailure || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockInlineRetry") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockBufferFailure") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLockedBufferFailure");
const exitPausedBuffer = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExitPausedBuffer");
const briefMediaFailure = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBriefMediaFailure");
const briefBuffer = briefMediaFailure || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBriefBufferRecovery");
const thirdBuffer = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBufferRetryLimit");
const laterMediaFailure = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLaterMediaFailure");
const secondBuffer = laterMediaFailure || thirdBuffer || briefBuffer || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSecondBufferTimeout");
const refreshBuffer = secondBuffer || reconnect || lockedFailure || exitPausedBuffer;
const pauseMidstream = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPauseMidstreamBuffer");
const midstream = pauseMidstream || refreshBuffer || macBuffer || androidBuffer || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMidstreamBuffer");
let releaseAt = 0, resumedBytes = 0;
const androidLogout = process.env.WWP_ANDROID_LOGOUT === "1";
const clientLogout = androidLogout || process.env.WWP_WINDOWS_LOGOUT === "1";
const singleEmailLogin = ["testLargeEmailLogin", "testSigningExpiry", "testCatalogCardHits", "testCastDisclosure"]
  .some(name => process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const landscapeRelogin = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLandscapeRelogin");
const delayedLogout = clientLogout || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDelayedLogout");
let logoutAttempts = 0, pendingLogout = false, overlap = false;
const switchShorts = process.env.WWP_BL_SWITCH === "1";
const macShortMigration = process.argv[2] === "--mac-stream" && process.argv.includes("--short-migration");
const macShortAutoplay = process.argv[2] === "--mac-stream" && process.argv.includes("--short-autoplay");
const mobileShortKeys = ["demo/first", "demo/episode", "demo/first", "demo/episode", "demo/episode",
  "demo/end", "demo/episode", "demo/episode", "demo/first", "demo/episode"];
const macPrivateExit = macShortAutoplay && process.argv.includes("--exit-private");
const macShortKeys = ["demo/first", "demo/episode", "demo/end"];
const restrictedConflict = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestrictedConflict");
const uploadShort = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testUploadShortMarker");
const remoteFilter = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRemoteChannelFilter");
const relabeledIntro = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRelabeledIntro");
const restartIntro = relabeledIntro || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestartSyncedIntro");
const syncedIntro = restartIntro || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSyncedIntro");
let introAdvanced = false;
const syncedChapter = syncedIntro || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSyncedChapter");
const lostProgressAck = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLostProgressAck");
const changedAfterAck = lostProgressAck && process.env.TEST_RUNNER_WWP_ACK_CHANGED === "1";
const retryChoices = lostProgressAck || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRetryProgressChoices");
const mixedProgress = retryChoices || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMixedProgressChoices");
let mixedResult;
const keepLocal = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testKeepLocalProgress");
const revokeAdoption = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSiteAdoptionRevoked");
const siteAdoptionRetry = revokeAdoption || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSiteAdoptionRetry");
let adoptionReady = 0;
const cancelSiteAdoption = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testCancelSiteAdoption");
let cancelledProgressReads = 0;
const siteProgressHold = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSiteProgressHold");
let progressAttempts = 0;
const restartAfterAdoption = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestartAfterAdoption");
const siteChapterTime = restartAfterAdoption || siteProgressHold || cancelSiteAdoption || siteAdoptionRetry || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSiteChapterTime");
const compareProgress = siteChapterTime || keepLocal || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testKeepSiteProgress");
let conflictReads = 0, conflictWrites = 0, finalProgress;
const keepNextChapter = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterBoundaryResume") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterPickerResume") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testKeepNextChapter");
const chapterServiceDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterServiceDelay");
const chapterRateLimit = chapterServiceDelay || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterPrivateCooldown") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterRateLimit");
let grantResumeAt = 0;
const repeatedDisconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterRepeatedDisconnect");
const chapterConnectionLost = repeatedDisconnect || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterConnectionLost");
const chapterRetry = chapterConnectionLost || chapterRateLimit || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterRetry");
const quickDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testQuickResumeDelay");
let quickReady = 0;
const quickResume = quickDelay || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testQuickResume");
const explicitChapterStop = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExplicitChapterStop");
const backwardChapterStop = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBackwardChapterStop");
const lastChapterStop = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLastChapterStop");
const chapterStop = lastChapterStop || backwardChapterStop || explicitChapterStop || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterStop");
const chapterStopRetry = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterStopRetry");
const rotatedChapterTime = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRotatedChapterTime");
const heldChapterSwipe = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testHeldChapterSwipe");
const chapterSwipe = heldChapterSwipe || rotatedChapterTime || chapterStopRetry || chapterStop || quickResume || chapterRetry || keepNextChapter || compareProgress || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChapterSwipe");
const sameFileRecovery = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMissingShortSameFile");
const missingShort = sameFileRecovery || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMissingShort");
const lateAudio = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLateAudioLanguage");
const audioTimeout = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testEpisodeAudioTimeout");
const audioLanguage = audioTimeout || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testEpisodeAudioLanguage");
const clearFinished = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testClearFinishedShort");
const finalShort = clearFinished || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testReopenFinalShort");
const resumeShortNext = ["testStreamPickerResume", "testShortNextResume", "testAutoShortNextResume"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const clearOlder = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testClearWithOlderProgress");
const olderShort = clearOlder || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testOlderResumeAndNextShort");
const restartShort = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestartFinishedShort");
const reopenShort = restartShort || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testReopenFinishedShort");
const dualSwipe = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDualAudioSwipe");
const reopenTruncated = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testReopenTruncatedShort");
const reopenMerged = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testReopenMergedShort");
const pausedEpisodeSwitch = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedEpisodeSwitch");
const episodeSwitch = pausedEpisodeSwitch || reopenTruncated || reopenMerged || ["testMutedEpisodeSwitch", "testSwipeUndoEpisodeSwitch"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const freshSeries = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testFreshSeries");
const pairedSeries = freshSeries || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPairedSeries");
let seriesSeconds;
let seriesReceiving = false;
const pairedHistory = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPairedHistory");
const pairedTest = pairedHistory || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPairedSwipe");
const historyWrites = [];
const limitedReceivers = new Set();
const secondDevice = process.env.WWP_SECOND_SIMULATOR;
if ((pairedSeries || pairedTest) && (!secondDevice || !/^[0-9a-f-]{36}$/i.test(secondDevice) ||
    process.argv.some(arg => arg.toLowerCase().includes(secondDevice.toLowerCase()))))
  throw new Error("Set WWP_SECOND_SIMULATOR to a different simulator UUID");
const swipeWrites = [];
const swipeResume = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSwipeResume");
const resumeList = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testResumeList");
const resumeAccess = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testResumeAccess");
let detailAttempts = 0, cancelledDetails = 0;
const longShortKeys = (revokeAdoption ? [96] : (chapterStop || rotatedChapterTime || heldChapterSwipe) ? [96] : keepNextChapter ? [96, 95, 96] : resumeShortNext ? [97, 96, 97] : clearOlder ? [94, 96, 94] : olderShort ? [94, 96, 97, 94] : clearFinished ? [120, 1] : finalShort ? [120] : lateAudio || reopenShort ? [96, 97] : audioTimeout ? [96, 97, 98, 98, 99] : audioLanguage ? [96, 97, 98, 99] : dualSwipe ? [96] : mixedProgress ? [96, 97] : compareProgress && !siteChapterTime ? [96] : chapterSwipe ? [96, 96] : missingShort ? [96, sameFileRecovery ? 96 : 98] : resumeAccess ? [96, 96] : pairedHistory ? [97, 96, 96]
  : resumeList ? [96, 97, 96]
  : pairedTest || swipeResume ? [96, 96, 96]
  : pausedEpisodeSwitch ? [96, 98, 98] : episodeSwitch ? [96, 98] : [96, 95, 96, 96]).map(n => "demo/part-" + n);
const longShortPicker = resumeShortNext || olderShort || finalShort || reopenShort || lateAudio || audioLanguage || dualSwipe || mixedProgress || chapterSwipe || missingShort || resumeAccess || resumeList || pairedTest || swipeResume || episodeSwitch || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLongShortPicker");
const stopRefresh = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testStopRefresh");
const switchDuringCheck = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testChannelDuringRecheck");
const backgroundCheck = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBackgroundDuringRecheck");
const delayedSite = backgroundCheck || switchDuringCheck || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDelayedSiteCatalog");
const scopeOnlyChange = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testScopeOnlyChange");
const macScopes = process.argv[2] === "--mac-stream" && process.argv.includes("--search-scopes");
const windowsRestore = process.argv[2] === "--catalog-only" && process.argv.includes("--windows-restore");
const androidKeep = process.argv[2] === "--catalog-only" && process.argv.includes("--android-keep");
const savedLoginCheck = androidKeep || windowsRestore;
const macKeepLogin = macScopes && process.argv.includes("--keep-login");
const pendingShort = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPendingShortEpisode");
const recentLayout = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRecentSearchLayout");
const mixedChannels = recentLayout || pendingShort || delayedSite || macScopes || scopeOnlyChange || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMixedChannels");
const slowShortCatalog = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSlowShortCatalog");
let shortRequests = 0, cancelledShorts = 0;
const blRestart = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBLShorts");
const pinCooldown = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentCooldown");
const pinExpiry = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentExpiry");
const cancelPinRecovery = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentCancelRecovery");
const pinRecovery = cancelPinRecovery || pinExpiry || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentRecovery");
const pinUpgrade = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentUpgrade");
const privateSearchSwitcher = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateSearchSwitcher");
const parentGate = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentGate");
const zoneCheck = privateSearchSwitcher || parentGate;
const loginSetupSwitcher = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLoginSetupSwitcher");
const setupWithoutUnlock = loginSetupSwitcher || ["testInitialPINExpiry", "testSetupSwitcher"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const pinLandscape = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testParentLandscape");
const privateFailure = ["testPrivateExitFailure", "testPrivateBackgroundFailure"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const privateGrant = privateFailure || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateExitGrant") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateBackgroundGrant");
const privateMedia = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateExitMedia") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateBackgroundMedia");
const privateRecovery = ["testPrivateCapture", "testPrivateControlCenter", "testPrivateLandscapeSwitcher", "testPrivateRotatedTimerSwitcher", "testPrivateSwitcher", "testPrivateLockedBackground", "testPrivateQuickResume", "testPrivateRecoveryReference"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const pinCheck = setupWithoutUnlock || privateRecovery || privateMedia || privateGrant || pinLandscape || pinUpgrade || pinRecovery || pinCooldown || zoneCheck;
const windowsZones = process.argv[2] === "--direct-check" && process.argv.includes("--windows-zones");
const mixedZoneFixture = windowsZones || (process.argv[2] === "--direct-check" && process.argv.includes("--android-zones"));
const blCheck = mixedZoneFixture || pinCheck || macShortMigration || restrictedConflict || uploadShort || stopRefresh || syncedChapter || slowShortCatalog || mixedChannels || longShortPicker || macShortAutoplay || process.env.WWP_BL_CHECK === "1" || blRestart;
const renewAddress = ["testMiniSlowGrant", "testSlowGrant", "testLargeSlowGrant"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const restoreCooldown = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestoreCooldown");
const restoreDraft = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestoreDraft");
const restoreExpiry = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRestoreExpiry");
let restoreAborts = 0;
const cancelRestore = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testCancelRestore");
const expiredEmailRelogin = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExpiredEmailRelogin");
const localLoginExpiry = expiredEmailRelogin || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLocalLoginExpiry");
const renewLogin = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRenewedLogin");
const settingsResume = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSettingsResume");
const offPage = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testOffPageResume");
const upgradeResume = offPage || settingsResume || ["testUpgradeResume", "testImmediateResume"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const emailPlaybackUpgrade = Number(process.env.TEST_RUNNER_WWP_AFTER_BUILD) >= 457 &&
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/testUpgradeResume");
const upgradeUnavailable = process.env.TEST_RUNNER_WWP_UPGRADE_503 === "1" &&
  (pinUpgrade || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testUpgradeResume"));
const keepRemoteRemoval = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testKeepRemoteRemoval");
const syncedRemoval = keepRemoteRemoval || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSyncedRemoval");
const retryRecentSync = syncedRemoval && process.env.TEST_RUNNER_WWP_RECENT_SYNC_RETRY === "1";
let remainingAfterRemoval;
const removalCheck = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testProgressRemoval");
const removalMembers = removalCheck ? new Map([["123456", randomUUID()], ["654321", randomUUID()]]) : null;
const cadence = ["testProgressCadence", "testBackgroundResume"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const emailUpgrade = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testEmailUpgrade");
const passcodeUpgrade = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPasscodeUpgrade");
const emailIdentityChange = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testEmailIdentityChange");
const durableEmail = emailIdentityChange || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDurableEmailLogin");
const persistentLogin = durableEmail || emailUpgrade || passcodeUpgrade || localLoginExpiry || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLockedLoginRetry") || restoreDraft || restoreCooldown || cadence || syncedRemoval || removalCheck || upgradeResume || renewLogin || cancelRestore || restoreExpiry || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPersistentLogin");
let issuedLogins = 0, checkedLogins = 0;
const pinRestoreChecks = upgradeUnavailable ? 3 : 2;
const existingPin = pinUpgrade && Number(process.env.TEST_RUNNER_WWP_BEFORE_BUILD) >= 350;
const inlineSetup = pinUpgrade && !existingPin && Number(process.env.TEST_RUNNER_WWP_AFTER_BUILD) >= 343;
const hiddenUpgrade = pinUpgrade && Number(process.env.TEST_RUNNER_WWP_AFTER_BUILD) >= 345;
let originalSession;
const interruptedBackgroundGrant = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBackgroundInterruptedGrant");
let heldGrant;
const backgroundGrant = interruptedBackgroundGrant || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBackgroundGrant");
const slowGrant = process.env.WWP_SLOW_GRANT === "1" || process.argv.includes("--slow-grant") || renewAddress;
let grantAttempts = 0, abortedGrants = 0;
const resumeReconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDisconnectDuringReconnect") ||
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/testResumeReconnect");
const slowStart = resumeReconnect || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testStartupReconnect") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSlowStart");
const delayed = new Set();
let cancelledStart = false;
const retryPlayer = process.env.TEST_RUNNER_WWP_RETRY_PLAYER === "1";
let failedRenewal = false;
const exitResumeRange = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExitResumeBlockedRange");
const blockedResume = exitResumeRange || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testResumeBlockedRange");
const partialJump = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExitPartialJump");
const delayedEnd = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDelayedEndDuringSeek");
const terminatePendingSwipe = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testTerminatePendingSwipe");
const exitPendingSeek = terminatePendingSwipe || delayedEnd || partialJump || blockedResume || ["testExitMixedScrub", "testExitPendingSeek", "testExitPendingSwipe", "testUndoPendingSwipe", "testTapAfterPendingSwipe"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const pausedScrubReconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedScrubReconnect");
const pausedGrantLimit = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedGrantLimit");
const pausedGrantDisconnect = pausedGrantLimit || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedGrantDisconnect");
const pausedReturn = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedReturnBeforeFailedSwipe");
const pausedManual = pausedReturn || pausedGrantLimit || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedManualRecovery");
const pausedReplacement = pausedGrantDisconnect || pausedManual || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedReplacementTimeout");
const pausedSwipeReconnect = pausedReplacement || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedSwipeReconnect");
const pausedSeekReconnect = pausedSwipeReconnect || pausedScrubReconnect || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedSeekReconnect");
const undoPausedSwipe = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testUndoPausedSwipe");
const undoBlockedScrub = undoPausedSwipe || ["testUndoBlockedScrub", "testUndoPlayingScrub", "testTapDuringPlayingScrub", "testSwipeDuringPlayingScrub"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const reopenAfterLimit = ["testSwipeReplacementLimit", "testTerminateReplacementLimit"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const returnBeforeJump = pausedReturn || ["testReturnBeforeFailedSwipe", "testLargeFailureLandscape"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const manualRecovery = pausedManual || returnBeforeJump;
const exhaustReplacement = manualRecovery || reopenAfterLimit;
const backgroundReplacement = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBackgroundReplacementTimeout");
const swipeGrantDisconnect = pausedGrantDisconnect || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSwipeGrantDisconnect");
const disconnectGrant = attempt => (swipeGrantDisconnect && attempt === 2) || (pausedGrantLimit && attempt === 3);
const exitManualRange = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExitManualRange");
const doubleReconnect = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedDoubleReconnect");
const manualRange = doubleReconnect || exitManualRange || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testManualReplacementRange");
const privateSwipeRange = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPrivateSwipeRange");
const rangeTimeout = privateSwipeRange || manualRange || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSwipeReplacementRange");
const slowReplacement = rangeTimeout || swipeGrantDisconnect || backgroundReplacement || pausedReplacement || exhaustReplacement || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSwipeReplacementTimeout");
const playingSwipeReconnect = partialJump || (slowReplacement && !pausedReplacement) || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPlayingSwipeReconnect");
const expiredSwipe = (playingSwipeReconnect || pausedSwipeReconnect) && process.env.TEST_RUNNER_WWP_SWIPE_EXPIRED === "1";
const repeatSwipe = expiredSwipe && pausedSwipeReconnect && process.env.TEST_RUNNER_WWP_REPEAT_SWIPE === "1";
const denyReplacement = expiredSwipe && pausedSwipeReconnect && process.env.TEST_RUNNER_WWP_DENY_REPLACEMENT === "1";
const rejectedPaths = new Set();
const swipeSeconds = expiredSwipe ? 600 : 2160;
const externalPause = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testExternalPauseManualRetry");
const zeroReplacement = externalPause || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedZeroReplacement");
const stalledSeekTest = zeroReplacement || playingSwipeReconnect || undoBlockedScrub || pausedSeekReconnect || exitPendingSeek || ["testDockExternalSeekExpiry", "testExternalPausedSeekExpiry", "testPausedSeekExpiry", "testStalledJump", "testStalledDoubleTap"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const stalledJump = stalledSeekTest || process.env.WWP_STALLED_JUMP === "1";
const seekHang = stalledJump || process.env.TEST_RUNNER_WWP_SLOW_RESUME === "seek";
let blockedAt, waitMs, blockedTail = 0, blockedCount = 0, pendingMedia = 0;
const segmentedRate = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSegmentedRateRestore");
const segmentedParts = new Set();
let segmentedRoot;
const reopenRate = segmentedRate || ["testReopenPlaybackRate", "testLimitedRateRestore"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const movieRelaunch = ["testInterruptedVolume", "testPausedMovieRelaunch", "testSwipeMovieRelaunch"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const hevcSample = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testStreamFrame") &&
  process.env.TEST_RUNNER_WWP_HEVC_SAMPLE;
if (hevcSample) {
  const file = statSync(hevcSample);
  if (!file.isFile() || file.size > 64 * 1024 * 1024) throw new Error("Expected a local HEVC fixture up to 64 MiB");
  const [stream] = JSON.parse(execFileSync("ffprobe", [
    "-v", "error", "-protocol_whitelist", "file", "-select_streams", "v:0", "-show_entries",
    "stream=codec_name,width,height,duration,profile,pix_fmt,color_space,color_transfer,color_primaries", "-of", "json", "-i", hevcSample
  ], {encoding:"utf8", timeout:10000, windowsHide:true})).streams;
  if (stream?.codec_name !== "hevc" || stream.width !== 3840 || stream.height !== 2160 ||
      !(Number(stream.duration) >= 24)) throw new Error("Expected 3840x2160 HEVC, at least 24 seconds");
  if (process.env.TEST_RUNNER_WWP_REQUIRE_PQ === "1" &&
      (stream.profile !== "Main 10" || stream.pix_fmt !== "yuv420p10le" || stream.color_space !== "bt2020nc" ||
       stream.color_transfer !== "smpte2084" || stream.color_primaries !== "bt2020"))
    throw new Error("Expected HEVC Main 10 with BT.2020 PQ");
  console.log("HEVC fixture", stream);
}
const replaySample = Boolean(hevcSample) || movieRelaunch || reopenRate || ["testHomeCardPlayback", "testDockResume", "testReopenSleepTimer", "testReopenMutedStream", "testUndoVolume", "testNativeRewind", "testPausedStepMenu", "testLateEndAfterRewind", "testRestartStream"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const burnedFit = ["testLandscapeLongSwipe", "testCaptionGestures", "testBurnedCaptionFit", "testBottomCaptionFit", "testLiveCaptionFit"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const playingDuration = (process.argv.includes("--short-swipe") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPlayingSwipeShort")) ? 100
  : process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPlayingSwipeEpisode") ? 1200
  : process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPlayingSwipeMovie") ? 7200 : undefined;
const emailDockPlayback = ["testDockBackground", "testDockReplacement", "testDockRewind", "testDockRewindExternalSeek", "testDockOrientation", "testDockLevels",
  "testDockHistoryCancel", "testDockHistoryAuto", "testDockAuto", "testDockCancelAuto", "testDockReopenAuto", "testDockResume", "testHomeCardPlayback"]
  .some(name => process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const castDisclosure = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testCastDisclosure");
const dockReplacement = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockReplacement");
const largeSeries = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLargeDock")
  && ["1", "2"].includes(process.env.TEST_RUNNER_WWP_LARGE_SERIES);
const largeSecond = largeSeries && process.env.TEST_RUNNER_WWP_LARGE_SERIES === "2";
const nativeScrubber = castDisclosure || dockReplacement || playingDuration !== undefined || burnedFit || persistentLogin || backgroundGrant || replaySample || ["testPlayingStepMenu", "testPausedTailNotification", "testPausedStepEnd", "testPausedSwipeBounds", "testStartupToggle", "testLandscapeLongSwipe", "testRotatedTabletGestures", "testTabletWindowGestures", "testTabletWindowSpeed", "testTabletSpeedDismissal", "testIdleSpeedMenu", "testFloatingPlayback", "testIdleVideo", "testRotateStream", "testDockRewind", "testDockRewindExternalSeek", "testDockOrientation", "testDockLevels", "testDockBackground", "testDockDisconnect", "testDockInterruption", "testLargeDockInterruption", "testPlaybackKeys", "testPlaybackLetterKeys", "testPausedJumpCancellation", "testDoubleTapRate", "testDoubleTapVideo", "testStreamFrame", "testPictureTaps", "testHoldDisconnect", "testInterruptedHold", "testVideoSwipes", "testInterruptedSeek", "testInterruptedScrub", "testInterruptedBrightness", "testHoldSpeed", "testMixedPlaybackRates", "testHoldDrift", "testPausedHoldSeek", "testCustomHoldSpeed", "testRouteBeforeRestore", "testRestoreBrightness", "testLargePlaybackLevels", "testLargeDock", "testDockZone", "testPlaybackDock", "testNativeScrubber", "testHourScrubber", "testFastJumpProgress", "testFastJumpPause", "testSleepTimer", "testLargeSubtitlePanel", "testCancelCaptionPicker", "testDisconnectCaptionPicker", "testLockedSleepTimer", "testPanelSleepTimer", "testSpeedPanelTimer", "testLargeTextScrubber", "testPausedNativeScrubber"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const longSwipe = nativeScrubber || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLongSwipe");
const largeScrubber = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLargeTextScrubber");
const hourCheck = process.env.TEST_RUNNER_WWP_HOUR === "1";
const retryCheck = process.env.TEST_RUNNER_WWP_SYNC_CHECK === "retry";
const nextResume = process.env.TEST_RUNNER_WWP_NEXT_RESUME === "1";
const autoCheck = hourCheck || nextResume || retryCheck || process.env.TEST_RUNNER_WWP_SYNC_CHECK === "auto";
let interruptedUpload = false;
const resumeOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSiteResume");
const resumeCheck = resumeOnly || process.argv[2] === "--resume-check";
const resumeMembers = new Set(), movedMembers = new Set();
let resumeReads = 0, resumeWrites = 0, movedProgress = false;
let mergedReads = 0;
const mergedSite = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMergedSite");
const syncCycle = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testProgressControlsCycle");
const cycleRequests = [];
let cycleSavedCount;
const syncCheck = syncCycle || pairedSeries || mergedSite || restrictedConflict || uploadShort || remoteFilter || syncedRemoval || mixedProgress || compareProgress || syncedChapter || pairedTest || resumeCheck || autoCheck || process.env.TEST_RUNNER_WWP_SYNC_CHECK === "1";
const seeded = new Set();
let syncHandler, syncStore;
const synced = new Map();
if (syncCheck) {
  const { handleMemberProgress } = await import("../api/src/member-progress.ts");
  const { LocalCollectionDocumentStore } = await import("../../packages/cache-store/src/member-collection-store.ts");
  const { mkdtempSync, rmSync } = await import("node:fs");
  const { tmpdir } = await import("node:os");
  const { join } = await import("node:path");
  const root = mkdtempSync(join(tmpdir(), "wwp-sync-ui-"));
  process.on("exit", () => rmSync(root, { recursive: true, force: true }));
  syncHandler = handleMemberProgress;
  syncStore = new LocalCollectionDocumentStore(root);
}

const here = fileURLToPath(new URL(".", import.meta.url));
const specsOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSpecs");
const specsCheck = process.argv[2] === "--specs-check";
const specsSessions = new Set();
const showcaseSessions = new Set();
const showcaseOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testShowcase");
const showcaseCheck = process.argv[2] === "--showcase-check";
const refreshDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testRefreshDelay");
let refreshReady = 0;
const searchTabs = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSearchTabs");
const discoverRefresh = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDiscoverRefresh");
const discoverySeeds = new Set();
const pullOnly = refreshDelay || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPullCatalog");
const detailDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDetailDelay");
let detailReady = 0, otherDetails = 0;
const pageDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPageRetryAfterSearch");
let pageReady = 0;
const searchDelay = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSearchDelay");
let searchReady = 0;
const delayedQueries = [], browseOffsets = [];
const browseOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testBrowse");
const browseCheck = process.argv[2] === "--browse-check";
const browseCalls = new Set();
let refreshAttempts = 0;
const randomSeeds = new Map();
const macIdle = process.argv[2] === "--mac-idle";
const idleReplay = macIdle || process.argv.includes("--idle-replay") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testIdleReplay");
const replayOnly = (idleReplay && process.argv[2] !== "--replay-check") || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testReplayExpiry");
const replayCheck = replayOnly || process.argv[2] === "--replay-check";
let replayQuotes = 0;
let admissionRequests = 0;
function replayPassed() {
  console.log({replayQuotes, admissionRequests, opened, released, outstanding: seats.size, activeSessions: sessions.size, mediaRequests});
  return (idleReplay ? replayQuotes === 2 && !admissionRequests && released === 0 : replayQuotes >= 2 && released === 1) && !opened && !seats.size && !sessions.size &&
    !cancelled && !mediaRequests && calls.has("logout");
}
const passcodeConfirmation = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPasscodeConfirmation");
let confirmationChecks = 0;
const checksByLogin = [];
const loginRecovery = process.env.WWP_LOGIN_RECOVERY === "1" || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLoginRecovery");
const cancelLogin = process.env.WWP_CANCEL_LOGIN === "1" || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLoginRecovery");
const cancelCheck = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLoginRecovery");
let loginInterrupted = false, nextLoginAt = 0, credentialSubmissions = 0;
function interruptResponse(res) {
  res.writeHead(200, {"Content-Type": "application/json", "Content-Length": "128"});
  res.write('{"result":');
  setTimeout(() => res.destroy(), 100);
}
const macConfirmation = process.argv[2] === "--mac-stream" && process.argv.includes("--confirmation-transport");
const confirmationTransport = process.argv.includes("--confirmation-transport") || macConfirmation || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testConfirmationTransport");
const confirmationTimeout = confirmationTransport && !macConfirmation && process.env.TEST_RUNNER_WWP_CONFIRM_TIMEOUT === "1";
const loginTimeout = cancelCheck && process.env.TEST_RUNNER_WWP_LOGIN_TIMEOUT === "1";
let timeoutStarted = false, timeoutClosedMs = 0;
const finalLogin = cancelCheck ? 7 : cancelLogin ? 6 : 5;
const invalidConfirmations = macConfirmation || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testConfirmationTransport")
  ? [{member: null}, {member: {id: " ", name: "viewer"}}, {role: "unknown"}, {csrfToken: " "}] : [];
const loginFailures = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testConfirmationTransport") ? [400, 401, 404, 408, 409, 504, 410] : [];
let loginAttempts = 0, loginAborts = 0, checkAborts = 0, loginLogouts = 0;
const androidDevices = process.argv[2] === "--direct-check" && process.argv.includes("--android-devices");
const tvDevices = process.argv.includes("-only-testing:TVTests/TelevisionTests/testLoginDevices");
const macDeviceUI = process.argv[2] === "--mac" && process.argv.includes("--device-ui");
const macDevices = macDeviceUI || (process.argv[2] === "--direct-check" && process.argv.includes("--mac-devices"));
const devicePlatform = androidDevices ? "android" : tvDevices ? "tvos" : macDevices ? "macos" : "ios";
const iosDevices = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLoginDevices");
const deviceTest = androidDevices || macDevices || tvDevices || iosDevices;
let deviceReads = 0, deviceDeletes = 0, installation, challenges = 0, replaced = false;
const directCatalog = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testCatalog");
const singleIntoMerged = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSingleIntoMerged");
const previousMerged = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPreviousMerged");
const boundaryResume = ["testMergedBoundary", "testMergedBoundaryKeys"]
  .some(name => process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`));
const mergedHistory = boundaryResume
  ? ["demo/episode", "demo/next", "demo/next"] : previousMerged ? ["demo/episode", "demo/next", "demo/episode"] : singleIntoMerged || ["testMergedAuto", "testMergedReview"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name))
  ? ["demo/next", "demo/episode", "demo/next"] : null;
const mergedBoundary = pairedSeries || mergedSite || mergedHistory !== null;
const mergedPausedRetry = ["testMergedPausedRetry", "testMergedMiniRetry"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const crossMissing = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMissingMergedCrossFile");
const dismissDockGap = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDismissDockGap");
const truncatedAuto = dismissDockGap || ["testTruncatedMergedAutoplay", "testDockTruncatedAutoplay"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const missingMerged = truncatedAuto || crossMissing || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMissingMergedEpisode");
const gapDockResume = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testGapDockResume");
const singleMergedPicker = gapDockResume || missingMerged || mergedPausedRetry || ["testSingleMergedPicker", "testSingleMergedPickerKeys"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const mergedPicker = singleMergedPicker || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMergedPicker");
const androidUHD = process.argv[2] === "--direct-check" && process.argv.includes("--uhd-series");
const uhdSeries = androidUHD || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSeriesVersions") &&
  process.env.TEST_RUNNER_WWP_UHD_SERIES === "1";
const qualityFailure = uhdSeries && process.env.TEST_RUNNER_WWP_QUALITY_FAILURE === "1";
const movieVersions = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testMovieVersions");
const movieFailure = movieVersions && process.env.TEST_RUNNER_WWP_MOVIE_FAILURE === "1";
const removedCut = movieVersions && !movieFailure && process.env.TEST_RUNNER_WWP_REMOVED_CUT === "1";
const movieRequests = ["demo/episode", "demo/next", "demo/director", "demo/next", "demo/director"];
const expectedSeries = dismissDockGap ? ["demo/episode"] : truncatedAuto ? ["demo/episode", "demo/next"] : crossMissing ? ["demo/episode", "demo/next", "demo/next", "demo/episode"] : (missingMerged || mergedPausedRetry || gapDockResume) ? ["demo/episode", "demo/episode"] : singleMergedPicker ? ["demo/episode"] : movieFailure ? ["demo/episode","demo/next","demo/director","demo/next"] : movieVersions ? (removedCut ? movieRequests : [...movieRequests, "demo/next"]) : qualityFailure ? ["demo/episode", "demo/high-1", "demo/episode"] : uhdSeries ? [
  ...(process.env.TEST_RUNNER_WWP_SWITCH_QUALITY === "1" ? ["demo/episode"] : []),
  "demo/high-1", "demo/high-2"
] : pairedSeries ? Array(freshSeries ? 2 : 3).fill("demo/next") : mergedSite ? ["demo/next", "demo/next"] : mergedPicker
  ? ["demo/episode", "demo/next", "demo/next", "demo/next", "demo/next"] : mergedHistory;
const reopenDockAuto = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockReopenAuto");
const cancelHistoryAuto = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockHistoryCancel");
const cancelDockAuto = cancelHistoryAuto || reopenDockAuto || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockCancelAuto");
const dockAuto = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockAuto")
  || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockHistoryAuto");
const tapEnd = singleMergedPicker || movieVersions || cancelDockAuto || mergedBoundary || ["testRepeatKeyboard", "testRepeatCurrentFile", "testRepeatToAutoplay", "testSeriesVersions", "testLegacySeriesGap", "testSeriesGap", "testMergedPicker", "testSwipeEndAuto", "testSwipeEndManual", "testCancelEpisodeStop", "testStopBeforeNext", "testSpeedPanelNextEpisode", "testSleepTimerEpisode", "testAudioLossBetweenEpisodes", "testAudioLossEpisode", "testRotatedEpisodePicker", "testLockedNextEpisode", "testDockHistoryAuto", "testDockAuto", "testTapEndAuto", "testTapEndManual"].some(name =>
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/" + name));
const reviewNext = tapEnd || directCatalog || process.argv.includes("--review-next");
const macInterrupted = process.argv[2] === "--mac-interrupted";
const interruptedOnly = macInterrupted || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testInterruptedGrant");
const usageCheck = process.argv.includes("--usage");
const lostGrant = interruptedOnly || process.argv[2] === "--lost-grant";
const stepsCheck = process.argv[2] === "--steps-check";
const posterCheck = process.argv[2] === "--poster-check";
const posterCounts = new Map();
const poster = readFileSync(new URL("WWP/Assets.xcassets/scene1.imageset/scene1.jpg", import.meta.url));
const audioCheck = process.env.TEST_RUNNER_WWP_AUDIO_CHECK === "1";
const embeddedOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testEmbeddedPlayback");
const embeddedCheck = embeddedOnly || process.env.TEST_RUNNER_WWP_EMBEDDED_CHECK === "1";
const shorterLinks = new Set();
const shortSample = longSwipe ? readFileSync(new URL("WWP/scene1.mp4", import.meta.url)) : null;
const audioVariants = audioLanguage ? new Map([
  ["demo/part-97", dualAudioSample(false, 1, ["eng", "fra"])],
  ["demo/part-98", dualAudioSample(false, 1, ["jpn", "eng"])]
]) : null;
const shortBounds = ["testInterruptedScrub", "testPausedTailNotification", "testPausedStepEnd"].some(name =>
  process.argv.includes(`-only-testing:WWPUITests/OnlineTests/${name}`)) ||
  (process.env.TEST_RUNNER_WWP_SHORT_BOUNDS === "1" && process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPausedSwipeBounds"));
const useHourSample = largeScrubber || hourCheck || stalledJump || (longSwipe && !shortBounds) || process.argv.includes("--long-swipe");
const video = hevcSample ? readFileSync(hevcSample) : burnedFit && process.env.WWP_FIT_SAMPLE ? readFileSync(process.env.WWP_FIT_SAMPLE) : lateAudio ? multiAudioSample(false, 2, ["eng", "jpn", "fra"]) : audioLanguage || dualSwipe ? dualAudioSample(false, 2) : useHourSample ? hourSample({ seconds: playingDuration, timecode: pausedScrubReconnect || largeScrubber || terminatePendingSwipe || partialJump || settingsResume || slowReplacement || pausedSwipeReconnect || undoPausedSwipe || (upgradeResume && process.env.TEST_RUNNER_WWP_UPGRADE_SWIPE === "1") }) : audioCheck || embeddedCheck || midstream ? dualAudioSample(embeddedCheck, thirdBuffer ? 6 : midstream ? 4 : 1) : readFileSync(new URL("WWP/scene1.mp4", import.meta.url));
// Force the new byte range beyond the buffered prefix for either swipe length.
const firstCutoff = Math.floor(video.length / (expiredSwipe ? (pausedSwipeReconnect ? 8 : 10) : 2));
const sessions = new Map();
const pairedMember = randomUUID();
const viewers = new Map();
const seats = new Map();
const streams = new Map();
let nextPreviews = 0, nextAdmissions = 0;
let opened = 0;
let mediaRequests = 0;
let usageReads = 0;
let heartbeats = 0;
let cancelled = 0;
let released = 0;
let expected = 0;
const calls = new Set();
let origin;
const macStream = macIdle || macInterrupted || process.argv[2] === "--mac-stream";
const mac = macStream || process.argv[2] === "--mac";
const shelves = new Map();
const shelfCheck = process.argv[2] === "--shelf-check";
let conflicts = 0;
const zoneShelfDetail = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testZoneShelfDetail");
let privateDetailStarts = 0, privateDetailCancellations = 0;
const zoneShelf = zoneShelfDetail || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testZoneShelf");
let zoneShelfReads = 0;
const shelfOffsets = [];
const shelfOnly = process.argv.includes("-only-testing:WWPUITests/OnlineTests/testShelf");
const refreshCheck = process.env.TEST_RUNNER_WWP_REFRESH === "1";
let accessReads = 0;
const member = { role: "member", ok: true, member: { id: "test", name: "测试观众", canPlay: false } };
const work = {
  assetKey: "test/item", publicId: "w_123", title: process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLargeDock") ? "极夜之湖与遥远星空下的漫长旅程 Polar Lake" : resumeList ? "极夜之湖 Polar Lake" : "极夜之湖", durationLabel: useHourSample ? "1:00:24" : "24 秒",
  metadata: { year: "2026", genres: ["风景"], posters: [{url: "/api/posters/lake"}] }
};

// Private fixtures persist restrictions for test/item across simulator launches.
if (shelfOnly) work.assetKey = "public-shelf";
if (searchTabs) work.assetKey = "public-search-tabs";
if (privateSwipeRange) Object.assign(work.metadata, {catalogSection:"extras", accessGroups:["bl"]});
const alternateMovie = {...work,assetKey:"second",publicId:"w_456",title:"日落之前"};
if (shelfCheck) work.metadata.kind = "series";

const appleAccess = (macStream && process.argv.includes("--access")) ||
  process.argv.includes("-only-testing:WWPUITests/OnlineTests/testPlaybackAccess");
const accessCheck = appleAccess || process.argv[2] === "--access-check";
const expireOnly = appleAccess && process.env.WWP_EXPIRE_ONLY === "1";
const accessStatuses = expireOnly ? [401] : [403, 404, 409, 410, 503, 429, 401];
const accessAttempts = [];
function accessFailed() {
  console.log({accessAttempts, unexpected, mediaRequests, activeSessions: sessions.size});
  return accessAttempts.join() !== accessStatuses.join() || unexpected ||
    directPaths.size || sessions.size || mediaRequests;
}
const directPaths = new Set();
const requestedEpisodes = [];
const readEpisodes = new Set();
const pathEpisode = new Map();
const nextPlayback = reviewNext || stepsCheck;

function nextFailed() {
  return nextPlayback && (requestedEpisodes.length !== initialRequests + 1 ||
    requestedEpisodes.at(-1) !== "demo/next" || !readEpisodes.has("demo/next"));
}
const redirectCheck = process.env.WWP_REDIRECT_CHECK === "1" || stalledSeekTest;
const redirected = new Set();
const redirects = new Map();
function redirectFailures() {
  return redirectCheck && redirected.size !== directPaths.size;
}
const renew = process.argv.includes("--renew") || ["1", "concurrent"].includes(process.env.WWP_RENEW_CHECK);
const initialRequests = tapEnd || androidBuffer || stepsCheck || (macStream && reviewNext) ? 1 : renew ? 3 : 2;
const expiredLinks = new Set();
let expireAfterRead;
let rejectedRanges = 0;
let unexpected = 0;
const server = createServer(async (req, res) => {
  const url = new URL(req.url, origin);
  const path = decodeURIComponent(url.pathname);
  if (deviceTest && ["/api/auth/email-login", "/api/auth/check"].includes(path)) {
    const header = req.headers["x-wwpdw-device"];
    if (!header?.startsWith(devicePlatform + ":") || !/^[a-z]+:[0-9a-f-]{36}$/i.test(header) || (installation && installation !== header)) unexpected++;
    installation = header;
  }
  if (delayedSite) console.log("site-event", path, resumeReads, unexpected);
  if (interruptedBackgroundGrant && path === "/test/background-grant" && req.method === "GET") {
    if (heldGrant) {
      interruptResponse(heldGrant);
      heldGrant = undefined;
      calls.add("interrupted-background-grant");
    }
    return send({attempts:nativePlaybackGrants.length, interrupted:Number(calls.has("interrupted-background-grant"))});
  }
  if (privateMedia && path === "/test/private-media" && req.method === "GET") {
    return send({blockedCount, pendingMedia});
  }
  if (chapterRetry && path === "/test/failed-grant" && req.method === "GET") {
    const failed = nativePlaybackGrants[1];
    if (!failed) return send({}, 404);
    return send({reference: failed.id.toLowerCase() + " · " + failed.attempt});
  }
  if (existingPin && checkedLogins === pinRestoreChecks && path === "/test/pin-verified" && req.method === "GET") {
    calls.add("pin-verified");
    return send({});
  }
  if (pinUpgrade && (checkedLogins === 2 || (existingPin && checkedLogins === pinRestoreChecks)) && !calls.has("pin-verified") && !path.startsWith("/api/auth/") && !(path === "/api/browse-assets" && !url.searchParams.has("channel")) && !path.startsWith("/api/posters/")) {
    // Report only the request category, never a private asset key or query.
    console.error("Unexpected request before PIN verification",
      path === "/api/member/collection" ? "collection" : "other");
    unexpected++;
    return send({},403);
  }
  if (path !== "/api/playback-diagnostic" && /^\/api\/(credit|member\/credit|assets\/|playback)/.test(path)) unexpected++;
  if (segmentedRoot && path.startsWith(segmentedRoot)) {
    const part = path.slice(segmentedRoot.length);
    if (!/^(index[.]m3u8|init[.]mp4|segment-0000[0-6][.]m4s)$/.test(part) ||
        req.headers.cookie || req.headers.authorization || req.headers["x-wwpdw-csrf-token"]) {
      unexpected++;
      return send({},403);
    }
    const file = readFileSync(new URL("../../.local-data/android/hls-vod/" + part, import.meta.url));
    segmentedParts.add(part);
    res.writeHead(200, {"Content-Type":part === "index.m3u8" ? "application/vnd.apple.mpegurl" : "video/mp4",
      "Content-Length":file.length});
    return res.end(file);
  }
  const seekCutoff = repeatSwipe && path === [...directPaths][1] ? Math.floor(video.length / 4) : firstCutoff;
  if (directPaths.has(path) || redirects.has(path)) {
    if (req.headers.cookie || req.headers.authorization || req.headers["x-wwpdw-csrf-token"]) {
      unexpected++;
      return send({},403);
    }
    if (redirects.has(path)) {
      const {location, status} = redirects.get(path);
      res.writeHead(status, {Location: location, "Cache-Control": "no-store"});
      return res.end();
    }
    if (redirectCheck) {
      if (url.searchParams.get("sig") !== "a+b/c=") {
        unexpected++;
        return send({},403);
      }
      redirected.add(path);
    }
    if (privateMedia || (audioTimeout && expiredLinks.has(path))) {
      blockedAt ??= Date.now();
      blockedCount++;
      pendingMedia++;
      const timer = setTimeout(() => send({}, 504), 45000);
      res.once("close", () => { clearTimeout(timer); pendingMedia--; });
      return;
    }
    if ((slowReplacement || zeroReplacement) && !rangeTimeout && !swipeGrantDisconnect && (path === [...directPaths][1] || ((exhaustReplacement || externalPause) && path === [...directPaths][2]))) {
      pendingMedia++;
      res.once("close", () => { pendingMedia--; });
      await new Promise(resolve => {
        const timer = setTimeout(resolve, 35000);
        res.once("close", () => { clearTimeout(timer); resolve(); });
      });
      if (!res.destroyed) return send({}, 504);
      calls.add("cancelled-slow-replacement");
      return;
    }
    if (denyReplacement && path === [...directPaths][1]) {
      rejectedPaths.add(path);
      rejectedRanges++;
      return send({}, 403);
    }
    if (seekHang && expiredLinks.has(path)) {
      const offset = Number(/^bytes=(\d+)-/.exec(req.headers.range ?? "")?.[1] ?? 0);
      // Deliver the prefix, then reject or stall subsequent ranges.
      if (exitPendingSeek && !blockedResume && directPaths.size > 1) unexpected++;
      pendingMedia++;
      res.once("close", () => { pendingMedia--; });
      if (offset < seekCutoff && !rejectedPaths.has(path)) return serveVideo();
      blockedTail++;
      if ((rangeTimeout || blockedResume) && path === [...directPaths][1]) calls.add("second-range");
      if (expiredSwipe) {
        rejectedPaths.add(path);
        rejectedRanges++;
        return send({}, 403);
      }
      blockedAt ??= Date.now();
      blockedCount++;
      await new Promise(resolve => {
        const timer = setTimeout(resolve, 45000);
        res.once("close", () => { clearTimeout(timer); resolve(); });
      });
      if (!res.destroyed) return send({}, 504);
      return;
    }
    if (expiredLinks.has(path)) {
      if (process.env.TEST_RUNNER_WWP_SLOW_RESUME === "1") {
        await new Promise(resolve => {
          const timer = setTimeout(resolve, 11000);
          res.once("close", () => { clearTimeout(timer); resolve(); });
        });
        if (res.destroyed) return;
      }
      rejectedRanges++;
      return send({}, 403);
    }
    if (slowStart && (!resumeReconnect || path !== directPaths.values().next().value) && !delayed.has(path)) {
      delayed.add(path);
      const first = delayed.size === 1;
      await new Promise(resolve => {
        const timer = setTimeout(resolve, first ? 15000 : 4000);
        res.once("close", () => {
          clearTimeout(timer);
          if (first && !res.writableEnded) { cancelledStart = true; console.log("Cancelled with grant count", directPaths.size); }
          resolve();
        });
      });
      if (res.destroyed) return;
    }
    readEpisodes.add(pathEpisode.get(path));
    return serveVideo(audioVariants?.get(pathEpisode.get(path)));
  }

  async function serveVideo(videoData = shorterLinks.has(path) ? shortSample : video) {
    const range = /^bytes=(\d+)-(\d*)$/.exec(req.headers.range ?? "");
    const start = range ? Number(range[1]) : 0;
    const end = Math.min(Number(range?.[2] || videoData.length - 1), videoData.length - 1);
    if (start > end) return send({},416);
    if (range) calls.add("range");
    if (path === expireAfterRead) expiredLinks.add(path);
    res.writeHead(range ? 206 : 200, {
      "Content-Type": "video/mp4", "Accept-Ranges": "bytes", "Content-Length": end - start + 1,
      ...(range ? {"Content-Range": `bytes ${start}-${end}/${videoData.length}`} : {})
    });
    if (seekHang && expiredLinks.has(path) && end >= seekCutoff) {
      blockedAt ??= Date.now();
      blockedCount++;
      // AVPlayer may keep reading a single open range instead of asking for the tail separately.
      if ((rangeTimeout || blockedResume) && path === [...directPaths][1]) calls.add("second-range");
      res.write(videoData.subarray(start, seekCutoff));
      return;
    }
    // Pace the fast-start MP4 so AVPlayer can estimate throughput and start before the stall.
    // All subsequent range requests share the same recovery deadline.
    const secondRange = secondBuffer && path === [...directPaths][1];
    const divider = thirdBuffer ? [6, 2, 1.2][[...directPaths].indexOf(path)] ?? 6
      : secondRange ? (briefBuffer ? 3 : 1.5) : androidBuffer ? 10 : 6;
    const boundary = Math.floor(videoData.length / divider);
    if (androidBuffer && !releaseAt && req.method === "GET") {
      await new Promise(resolve => setTimeout(resolve, 5500));
      if (res.destroyed) return;
    }
    if (refreshBuffer && path === [...directPaths][thirdBuffer ? 3 : secondBuffer ? 2 : 1] && req.method === "GET" && end >= boundary) {
      resumedBytes += end - start + 1;
    } else if (midstream && end >= boundary && req.method === "GET") {
      for (let offset = start; offset < boundary; offset += 32768) {
        if (res.destroyed) return;
        res.write(videoData.subarray(offset, Math.min(offset + 32768, boundary)));
        await new Promise(resolve => setTimeout(resolve, 180));
      }
      releaseAt ||= Date.now() + (thirdBuffer ? 300000 : secondBuffer ? 180000 : refreshBuffer ? 60000 : pauseBuffer ? 61000 : androidBuffer ? 16500 : 29000);
      let nextByte = Math.max(boundary, start);
      if (Date.now() < releaseAt) {
        await new Promise(resolve => {
          // Keep the socket alive without delivering enough to resume playback.
          const limited = (reconnect || androidBuffer) && process.env.WWP_LIMITED_TRANSFER === "1";
          const drip = (limited || secondBuffer || pauseBuffer || lockedFailure) && setInterval(() => {
            const stop = Math.min(end, nextByte + (limited ? 1024 : 1));
            if (nextByte < stop && !res.destroyed) {
              res.write(videoData.subarray(nextByte, stop));
              nextByte = stop;
            }
          }, limited ? 250 : 6000);
          if (exitPausedBuffer) pendingMedia++;
          const timer = setTimeout(finish, releaseAt - Date.now());
          function finish() {
            if (exitPausedBuffer) pendingMedia--;
            clearInterval(drip);
            clearTimeout(timer);
            res.off("close", finish);
            resolve();
          }
          res.once("close", finish);
        });
      }
      if (res.destroyed) return;
      const tail = videoData.subarray(nextByte, end + 1);
      resumedBytes += tail.length;
      if (pauseMidstream && tail.length) console.log("Buffer data resumed", tail.length);
      return res.end(tail);
    }
    return res.end(videoData.subarray(start,end+1));
  }
  if (path.startsWith("/api/playback-admission/")) admissionRequests++;
  if (path.startsWith("/api/media/") || path.startsWith("/api/hls/")) mediaRequests++;
  function send(data, status = 200) {
    res.writeHead(status, { "Content-Type": "application/json" });
    res.end(JSON.stringify(data));
  }
  if (req.method === "POST" && req.headers.origin !== origin) return send({}, 403);
  if (req.method === "POST" && ["/api/auth/login", "/api/auth/email-login"].includes(path)) {
    let raw = "";
    for await (const chunk of req) raw += chunk;
    const body = JSON.parse(raw);
    if (deviceTest) {
      if (!body.replaceDevice) {
        challenges++;
        return send({ code: "DEVICE_LIMIT", remaining: 1, limit: 3, devices: ["macOS", "Android", "Windows"].map((name, i) => ({
          device: name + " App", suffix: "old00" + i, lastSeenAt: new Date().toISOString(), replaceDevice: "choice" + i
        })) }, 409);
      }
      if (body.replaceDevice !== "choice1" || challenges !== (iosDevices || macDeviceUI ? 2 : 1) || sessions.size) unexpected++;
      replaced = true;
    }
    if (searchTabs && (path !== "/api/auth/email-login" || "passcode" in body || sessions.size ||
        body.email !== ["viewer@example.test", "second@example.test"][issuedLogins])) unexpected++;
    if (passcodeUpgrade && (issuedLogins === 0
      ? path !== "/api/auth/login"
      : path !== "/api/auth/email-login" || body.email !== "viewer@example.test" || sessions.size !== 0)) unexpected++;
    if ((singleEmailLogin || landscapeRelogin || emailDockPlayback || expiredEmailRelogin) && (path !== "/api/auth/email-login" || body.email !== "viewer@example.test" ||
        body.password !== "123456" || "passcode" in body)) unexpected++;
    if (landscapeRelogin && issuedLogins === 1 && !calls.has("wide-login")) {
      calls.add("wide-login");
      await new Promise(resolve => {
        const timer = setTimeout(resolve, 12000);
        res.once("close", () => { clearTimeout(timer); resolve(); });
      });
      if (res.destroyed) { calls.add("wide-cancel"); return; }
      unexpected++;
    }
    if (landscapeRelogin && issuedLogins === 1) {
      if (!calls.has("wide-limit")) {
        calls.add("wide-limit");
        nextLoginAt = Date.now() + 8000;
        res.setHeader("Retry-After", "8");
        return send({}, 429);
      }
      if (Date.now() < nextLoginAt) unexpected++;
    }
    if (loginSetupSwitcher) await new Promise(resolve => setTimeout(resolve, 10000));
    if (pinRecovery && body.email === "bl@example.test" && calls.has("wrong-password")) {
      if (Date.now() < nextLoginAt || body.password !== "123456") unexpected++;
      if (!calls.has("recovery-wait")) {
        calls.add("recovery-wait");
        nextLoginAt = Date.now() + 8000;
        res.setHeader("Retry-After", "8");
        return send({}, 503);
      }
      calls.add("recovery-retry");
    }
    if ((pinRecovery || inlineSetup) && body.password === "invalid-test") {
      calls.add("wrong-password");
      return send({}, 401);
    }
    if (path.endsWith("email-login") ? !(body.email && body.password) : !body.passcode) return send({}, 401);
    if (passcodeConfirmation) {
      if (Date.now() < nextLoginAt) unexpected++;
      loginAttempts++;
      if (path !== "/api/auth/login" || body.passcode !== "123456") {
        unexpected++;
        return send({}, 400);
      }
      if (loginAttempts === 1) return send({}, 401);
    }
    if (confirmationTransport) {
      if (path !== "/api/auth/email-login") unexpected++;
      if (body.email !== "viewer@example.test" || body.password !== "fixture-only") unexpected++;
      if (loginFailures.length) return send({}, loginFailures.shift());
      loginAttempts++;
    }
    if (loginRecovery) {
      credentialSubmissions++;
      if (process.env.WWP_REQUIRE_LOGIN_LENGTH === "1" && !req.headers["content-length"]) {
        console.log("Login POST missing Content-Length");
        unexpected++;
        return send({}, 411);
      }
      if (path !== "/api/auth/email-login" || body.email !== "viewer@example.test" || body.password !== "fixture-only") {
        unexpected++;
        return send({}, 400);
      }
      if (loginTimeout && !timeoutStarted) {
        timeoutStarted = true;
        const started = Date.now();
        // Let the unmodified client time out. Do not synthesize an HTTP error.
        res.once("close", () => {
          timeoutClosedMs = Date.now() - started;
          console.log("Timed-out request closed after ms", timeoutClosedMs);
        });
        return;
      }
      if (cancelCheck && !loginInterrupted) {
        loginInterrupted = true;
        return interruptResponse(res);
      }
      loginAttempts++;
      // Deliberately exceed the default 20-second request timeout.
      if (cancelLogin && loginAttempts === 5) {
        await new Promise(resolve => {
          const timeout = setTimeout(resolve, 24000);
          res.once("close", () => { clearTimeout(timeout); resolve(); });
        });
        if (res.destroyed) { loginAborts++; return; }
        unexpected++;
      }
      if (loginAttempts === finalLogin) await new Promise(resolve => setTimeout(resolve, 24000));
      if (cancelCheck && loginAttempts === 3) {
        nextLoginAt = Date.now() + 6000;
        res.setHeader("Retry-After", "6");
      }
      if (loginAttempts > 3 && Date.now() < nextLoginAt) unexpected++;
      if (loginAttempts <= 3) return send({}, [400, 401, 429][loginAttempts - 1]);
      if (loginAttempts === 4) return send({csrfToken: randomUUID()});
    }
    calls.add(path);
    if (delayedLogout && pendingLogout) overlap = true;
    const cookie = "wwpdw_session=" + randomUUID();
    if ((inlineSetup || windowsRestore || cancelPinRecovery) && !issuedLogins) originalSession = cookie;
    const csrfToken = randomUUID();
    sessions.set(cookie, csrfToken);
    if (body.passcode === "showcase") showcaseSessions.add(cookie);
    shelves.set(cookie, { revision: "0", entries: shelfOnly
      ? [{ assetKey: work.assetKey, result: work, watchedAt: new Date().toISOString() }]
      : [] });
    if (body.passcode === "specs" || specsCheck) specsSessions.add(cookie);
    if (searchTabs || removalMembers?.has(body.passcode) || ((slowStart || longSwipe || tapEnd) && body.passcode === "123456") || (replayOnly && body.passcode === "replay") || (interruptedOnly && body.passcode === "interrupt") || (embeddedOnly && body.passcode === "embedded") || (body.email && body.email !== "readonly@example.test") || specsSessions.has(cookie) || (resumeOnly && ["resume", "empty"].includes(body.passcode))) {
      viewers.set(cookie, { ...member, member: { ...member.member, id: removalMembers?.get(body.passcode) ?? (pairedSeries || pairedTest || (macStream && syncCheck) ? pairedMember : randomUUID()), canPlay: !refreshCheck } });
      if (privateSwipeRange) Object.assign(viewers.get(cookie).member, {contentScopes:["extras","bl"], vipTypes:["bl"]});
      if (pairedHistory && body.email === "cinema@example.test") {
        Object.assign(viewers.get(cookie).member, {contentScopes: [], vipTypes: ["cinema"]});
        limitedReceivers.add(cookie);
      }
      if (pinCooldown && body.email === "adult@example.test") {
        Object.assign(viewers.get(cookie).member, {contentScopes: ["extras","adult"], vipTypes: ["adult"]});
        calls.add("adult-member");
      }
      if (blCheck && body.email === "mixed@example.test") {
        Object.assign(viewers.get(cookie).member, { contentScopes: ["extras","bl"], vipTypes: ["cinema","bl"] });
      }
      if (offPage || zoneCheck || zoneShelf) Object.assign(viewers.get(cookie).member,
        {contentScopes:["extras","bl","adult"], vipTypes:["cinema","bl","adult"]});
      if (blCheck && (body.email === "bl@example.test" || (finalShort && body.email === "second@example.test"))) {
        if (mixedZoneFixture || macShortMigration || pinRecovery || pinUpgrade || pinLandscape) viewers.get(cookie).member.id = pairedMember;
        Object.assign(viewers.get(cookie).member, { contentScopes: ["extras", "bl"], vipTypes: ["bl"] });
      }
      if (resumeOnly && body.passcode === "resume") resumeMembers.add(viewers.get(cookie).member.id);
      if (!specsSessions.has(cookie)) expected++;
    }
    if (process.argv.includes("-only-testing:WWPUITests/OnlineTests/testDockZone")) {
      viewers.get(cookie).member.vipTypes = ["cinema", "bl"];
    }
    if (savedLoginCheck && !issuedLogins) {
      Object.assign(viewers.get(cookie).member, {contentScopes: ["extras", "bl"], vipTypes: ["cinema", "bl"]});
    }
    // Exercise older auth/check responses without an account-type flag.
    if (body.email && viewers.has(cookie) && !renewLogin && !macKeepLogin) viewers.get(cookie).member.emailAccount = true;
    if (renewLogin || emailIdentityChange) viewers.get(cookie).member.vipTypes = ["cinema"];
    issuedLogins++;
    if (localLoginExpiry) setTimeout(() => sessions.delete(cookie), 10000).unref();
    if (savedLoginCheck && !process.argv.includes("--max-age")) {
      res.setHeader("Set-Cookie", cookie + "; Path=/; HttpOnly; SameSite=Lax; Expires=" + new Date(Date.now() + 3600000).toUTCString());
    } else res.setHeader("Set-Cookie", cookie + "; Path=/; HttpOnly; SameSite=Lax" + (localLoginExpiry ? "; Max-Age=10" : renewLogin ? "; Max-Age=15" : ((lostProgressAck && process.env.TEST_RUNNER_WWP_ACK_RESTART === "1") || delayedSite || finalShort || restartShort || reopenTruncated || reopenMerged || pinCheck || restartIntro || syncCycle || persistentLogin || macKeepLogin || androidKeep || reopenAfterLimit || pausedReturn || terminatePendingSwipe || movieRelaunch || movieVersions || mergedPicker || boundaryResume || restartAfterAdoption || blRestart || pairedHistory || restrictedConflict) ? "; Max-Age=3600" : ""));
    return send({ auth: member, csrfToken });
  }
  const cookie = req.headers.cookie;
  if (inlineSetup && path === "/api/direct-download" && cookie !== originalSession) unexpected++;
  if (inlineSetup && path === "/api/auth/logout" && cookie === originalSession && requestedEpisodes.length < 2) unexpected++;
  if (path === "/api/auth/check") checkedLogins++;
  const csrfToken = sessions.get(cookie);
  if (!csrfToken) return send({}, 401);
  if (windowsRestore && path === "/api/auth/check" && checkedLogins <= 5) {
    if (cookie !== originalSession || Date.now() < nextLoginAt) unexpected++;
    if (checkedLogins === 2) {
      nextLoginAt = Date.now() + 900;
      return send({}, 408);
    }
    if (checkedLogins === 4) {
      const clock = Math.floor(Date.now() / 1000) * 1000 - 3600000;
      nextLoginAt = Date.now() + 2000;
      res.setHeader("Date", new Date(clock).toUTCString());
      res.setHeader("Retry-After", new Date(clock + 2000).toUTCString());
      return send({}, 503);
    }
  }
  if (androidKeep && path === "/api/auth/check" && checkedLogins === 2) {
    res.setHeader("Retry-After", "1");
    return send({}, 503);
  }
  if (macKeepLogin && path === "/api/auth/check" && checkedLogins === 2) return send({}, 503);
  if (renewLogin && path === "/api/auth/check" && checkedLogins === 2) {
    res.setHeader("Set-Cookie", cookie + "; Path=/; HttpOnly; SameSite=Lax; Max-Age=3600");
  }
  if (path === "/api/auth/check" && ((cancelRestore && checkedLogins === 2) || (restoreDraft && checkedLogins === 5))) {
    await new Promise(resolve => {
      const timer = setTimeout(resolve, 15000);
      res.once("close", () => { clearTimeout(timer); resolve(); });
    });
    if (res.destroyed) { restoreAborts++; return; }
  }
  if (cancelRestore && path === "/api/auth/check" && checkedLogins === 3) {
    if (restoreAborts !== 1) unexpected++;
    await new Promise(resolve => setTimeout(resolve, 3500));
  }
  if (upgradeUnavailable && path === "/api/auth/check") {
    if (Date.now() < nextLoginAt) unexpected++;
    if (checkedLogins === 2) {
      if (requestedEpisodes.length !== 1) unexpected++;
      nextLoginAt = Date.now() + 8000;
      res.setHeader("Retry-After", "8");
      return send({}, 503);
    }
  }
  if (restoreCooldown && path === "/api/auth/check") {
    if (Date.now() < nextLoginAt) unexpected++;
    if (checkedLogins === 2 || checkedLogins === 3) {
      nextLoginAt = checkedLogins === 2 ? Date.now() + 12000 : Math.ceil((Date.now() + 11000) / 1000) * 1000;
      if (checkedLogins === 3) res.setHeader("Date", new Date(Date.now() - 3600000).toUTCString());
      res.setHeader("Retry-After", checkedLogins === 2 ? "12" : new Date(nextLoginAt - 3600000).toUTCString());
      return send({}, checkedLogins === 2 ? 429 : 503);
    }
  }
  if (restoreDraft && path === "/api/auth/check") {
    if (checkedLogins === 6 && restoreAborts !== 1) unexpected++;
    if (Date.now() < nextLoginAt) unexpected++;
    if ([2, 3].includes(checkedLogins)) return send({}, 503);
    if (checkedLogins === 4) {
      nextLoginAt = Date.now() + 4000;
      res.setHeader("Retry-After", "4");
      return send({}, 503);
    }
  }
  if (restoreExpiry && path === "/api/auth/check") {
    if ([2, 6, 7].includes(checkedLogins)) return send({}, 503);
    if (checkedLogins === 4) return interruptResponse(res);
    if (checkedLogins === 9) return send({}, 408);
    if (checkedLogins === 11) return send({}, 504);
    if (checkedLogins === 13) return send({}, 409);
    if (checkedLogins === 15) {
      nextLoginAt = Date.now() + 6000;
      res.setHeader("Retry-After", "6");
      return send({}, 408);
    }
    if (checkedLogins === 16 && Date.now() < nextLoginAt) unexpected++;
    if (checkedLogins === 17) { sessions.delete(cookie); return send({}, 401); }
  }
  if (path === "/api/auth/check" && confirmationTransport) {
    checksByLogin.push(loginAttempts);
    const attempt = loginAttempts - invalidConfirmations.length;
    if (attempt <= 0) return send({role: "member", member: {id: "a", name: "viewer"},
      csrfToken: "fixture", ...invalidConfirmations[loginAttempts - 1]});
    if (confirmationTimeout && attempt === 1) {
      const started = Date.now();
      res.once("close", () => { timeoutClosedMs = Date.now() - started; });
      return;
    }
    if (attempt === 1 + Number(confirmationTimeout) ||
        checksByLogin.filter(n => n === loginAttempts).length === 1) return interruptResponse(res);
  }
  if (path === "/api/auth/check" && passcodeConfirmation) {
    confirmationChecks++;
    checksByLogin.push(loginAttempts);
    if (loginAttempts === 2) return send({}, 503);
    if (loginAttempts === 3) {
      nextLoginAt = Math.ceil((Date.now() + 6000) / 1000) * 1000;
      res.setHeader("Retry-After", new Date(nextLoginAt).toUTCString());
      return send({}, 429);
    }
    if (loginAttempts === 4) {
      nextLoginAt = Date.now() + 30000;
      res.setHeader("Retry-After", "30");
      return send({}, 503);
    }
    if (checksByLogin.filter(n => n === 5).length === 1) return send({}, 502);
    await new Promise(resolve => setTimeout(resolve, 24000));
  }
  if (path === "/api/auth/check" && cancelCheck && loginAttempts >= 6) {
    checksByLogin.push(loginAttempts);
    if (checksByLogin.filter(n => n === loginAttempts).length === 1) {
      return send({}, loginAttempts === 6 ? 504 : 503);
    }
  }
  if (path === "/api/auth/check" && cancelCheck && loginAttempts === 6) {
    await new Promise(resolve => {
      const timeout = setTimeout(resolve, 24000);
      res.once("close", () => { clearTimeout(timeout); resolve(); });
    });
    if (res.destroyed) { checkAborts++; return; }
    unexpected++;
  }
  if (path === "/api/auth/check" && refreshCheck) {
    const viewer = viewers.get(cookie);
    accessReads++;
    if (accessReads === 2) return send({}, 503);
    if (accessReads === 4) {
      viewer.member.canPlay = true;
      sessions.set(cookie, randomUUID());
    }
    return send({...viewer, csrfToken: sessions.get(cookie)});
  }
  if (mixedChannels && path === "/api/auth/check" && calls.has("range") && !calls.has("lost-shorts")) {
    Object.assign(viewers.get(cookie).member, scopeOnlyChange ? {contentScopes: []} : {contentScopes: [], vipTypes: ["cinema"]});
    calls.add("lost-shorts");
  }
  if (revokeAdoption && path === "/api/auth/check" && detailAttempts === 2) {
    calls.add("adoption-revoked");
    Object.assign(viewers.get(cookie).member, {contentScopes: [], vipTypes: ["cinema"]});
  }
  if (restrictedConflict && path === "/api/auth/check" && checkedLogins === 2) {
    Object.assign(viewers.get(cookie).member, {contentScopes: [], vipTypes: ["cinema"]});
  }
  if (limitedReceivers.has(cookie) && path === "/api/auth/check" && calls.has("limited-read")) {
    Object.assign(viewers.get(cookie).member, {contentScopes: ["extras", "bl"], vipTypes: ["bl"]});
    limitedReceivers.delete(cookie);
    calls.add("restored-scope");
  }
  if (blRestart && path === "/api/auth/check" && [2, 3, 4, 5].includes(checkedLogins)) {
    const profile = viewers.get(cookie).member;
    Object.assign(profile, [2, 4].includes(checkedLogins)
      ? {contentScopes: [], vipTypes: ["cinema"]}
      : {contentScopes: ["extras", "bl"], vipTypes: ["bl"]});
  }
  if (cancelPinRecovery && path === "/api/auth/check" && checkedLogins === 2) {
    if (cookie === originalSession || sessions.size !== 2) unexpected++;
    await new Promise(resolve => {
      const timer = setTimeout(resolve, 15000);
      res.once("close", () => { clearTimeout(timer); resolve(); });
    });
    if (res.destroyed) { checkAborts++; return; }
    unexpected++;
  }
  if (pinRecovery && !cancelPinRecovery && !pinExpiry && path === "/api/auth/check" && checkedLogins === 2) {
    const profile = viewers.get(cookie).member;
    if (profile.id !== pairedMember || !profile.emailAccount || sessions.size !== 2) unexpected++;
    profile.emailAccount = false;
    calls.add("pin-account-mismatch");
  }
  if (emailIdentityChange && path === "/api/auth/check") {
    viewers.get(cookie).member.emailAccount = checkedLogins === 2;
  }
  if (path === "/api/auth/check") return send({ ...(viewers.get(cookie) ?? member), csrfToken });
  if (deviceTest && path === "/api/auth/devices" && req.method === "GET") {
    deviceReads++;
    const time = new Date().toISOString();
    return send({devices: [true, false].map(current => ({
      id: (current ? "a" : "b").repeat(64), device: current ? ({android:"Android", macos:"macOS", tvos:"tvOS", ios:"iOS"}[devicePlatform] + " App") : "网页 · Safari",
      activeCount: current || !deviceDeletes ? 1 : 0, current, legacy: false, lastSeenAt: time,
      logins: [{createdAt: time, provider: "password", status: current || !deviceDeletes ? "active" : "revoked"}]
    }))});
  }
  if (deviceTest && path === "/api/auth/devices/" + "b".repeat(64) && req.method === "DELETE") {
    if (req.headers["x-wwpdw-csrf-token"] !== csrfToken || req.headers.origin !== origin) return send({}, 403);
    deviceDeletes++;
    return send({self: false});
  }
  if (path === "/api/auth/logout" && req.method === "POST") {
    if (req.headers["x-wwpdw-csrf-token"] !== csrfToken) return send({}, 403);
    if (savedLoginCheck || searchTabs || loginRecovery || passcodeConfirmation || confirmationTransport) loginLogouts++;
    sessions.delete(cookie);
    randomSeeds.delete(cookie);
    showcaseSessions.delete(cookie);
    specsSessions.delete(cookie);
    calls.add("logout");
    if (cancelPinRecovery && cookie !== originalSession) {
      if (!sessions.has(originalSession)) unexpected++;
      if (++loginLogouts === 2) {
        await new Promise(resolve => setTimeout(resolve, 10000));
        calls.add("late-verification-logout");
      }
    }
    if (delayedLogout) {
      if (++logoutAttempts === 1) {
        pendingLogout = true;
        await new Promise(resolve => setTimeout(resolve, androidLogout ? 15000 : 10000));
        pendingLogout = false;
      }
      return send({}, 503);
    }
    return send({ ok: true });
  }
  if (path === "/api/member/credit-usage" && req.method === "GET" && (interruptedOnly || usageCheck)) {
    if (url.searchParams.get("limit") !== "50") return send({}, 400);
    usageReads++;
    const id = usageReads === 2 ? "wrong-account" : viewers.get(cookie).member.id;
    const entries = [
      {id:"one", reason:"playback_stream", credits:2, assetKey:"demo/episode", title:"极夜之湖 · 第一集",
        line:"international", chargedAt:"2026-12-15T09:00:00.000Z"},
      {id:"two", reason:"cache_reserved", credits:0.25, assetKey:"cache", title:"旧时光",
        chargedAt:"2026-12-14T09:00:00Z"}
    ];
    return send({member:{id, name:"测试观众", credits:{unit:"clover",unitSymbol:"🍀",remaining:17.75}},
      entries: usageReads === 3 ? [] : entries});
  }
  const collection = shelves.get(cookie);
  if (zoneShelfDetail && path === "/api/library-assets/shelf-private") {
    privateDetailStarts++;
    const timer = setTimeout(() => send({}, 503), 20000);
    res.once("close", () => {
      clearTimeout(timer);
      if (!res.writableEnded && !calls.has("logout")) privateDetailCancellations++;
    });
    return;
  }
  if (windowsZones && path === "/api/member/collection" && req.method === "GET") {
    calls.add("windows-zone-shelf");
    const entry = (assetKey, accessGroups) => ({assetKey, result: {
      ...work, assetKey, metadata: {...work.metadata, accessGroups}
    }});
    return send({revision: "1", entries: [
      entry(work.assetKey, ["adult"]), entry("ordinary", ["bl"]), entry("safe-film", [])
    ]});
  }
  if (zoneShelf && path === "/api/member/collection" && req.method === "GET") {
    const read = ++zoneShelfReads;
    console.log("Shelf read", read, "offsets", shelfOffsets.length, "time", new Date().toISOString());
    if (read === 2) {
      await new Promise(resolve => setTimeout(resolve, 2200));
      return send({}, 503);
    }
    function entry(assetKey, title, mark, accessGroups) {
      const credits = assetKey === "public" ? {directors:["Mira"], people:["Renée"]} : {people:["Orion"]};
      return {assetKey, [mark + "At"]:new Date().toISOString(),
        result:{...work, assetKey, publicId:"shelf-" + assetKey, title, metadata:{...work.metadata, ...credits, catalogSection:"extras",accessGroups}}};
    }
    return send({revision:String(read),entries:[
      entry("home","旧分类作品","wantToWatch",read === 1 ? [] : ["bl"]),
      entry("public","普通短剧","watched",[]),
      {...entry("private","错配的专区条目","watched",["bl"]),assetKey:"safe-next"},
      {assetKey:"safe-last",watchedAt:new Date().toISOString(),result:{assetKey:"safe-last",title:"分类缺失"}},
      entry("private","秘密短剧","watching",["BL"]),
      entry("adult","秘密分组","watched",["bl","成人"]),
      entry("unknown","未配置","wantToWatch",["future-group"])
    ]});
  }
  if (path === "/api/member/collection" && req.method === "GET") return send(collection);
  if (path === "/api/member/collection/mark" && req.method === "POST") {
    if (zoneShelf) { unexpected++; return send({}, 400); }
    if (req.headers["x-wwpdw-csrf-token"] !== csrfToken) return send({}, 403);
    let raw = "";
    for await (const chunk of req) raw += chunk;
    const body = JSON.parse(raw);
    if (body.assetKey !== work.assetKey || typeof body.active !== "boolean") return send({}, 400);
    const first = collection.revision === "0";
    if (body.mark !== (first ? "wantToWatch" : "watched") ||
        body.active !== (collection.revision !== "3")) return send({}, 400);
    if (collection.revision === "1") {
      collection.revision = "2";
      if (shelfCheck) {
        collection.entries = [{ assetKey: work.assetKey, result: work, watchingAt: new Date().toISOString() }];
        conflicts++;
      }
    }
    if (body.revision !== collection.revision) return send({}, 409);
    collection.revision = String(Number(collection.revision) + 1);
    collection.entries = body.active ? [{assetKey: work.assetKey, result: work, [body.mark + "At"]: new Date().toISOString()}] : [];
    return send(collection);
  }
  if (viewers.has(cookie)) {
    if (delayedSite && path === "/api/library-assets/ordinary") {
      if (backgroundCheck && calls.has("restricted-detail") && !calls.has("background-start")) {
        calls.add("background-start");
        await new Promise(resolve => {
          const timeout = setTimeout(resolve, 12000);
          res.once("close", () => { clearTimeout(timeout); resolve(); });
        });
        if (res.destroyed) { calls.add("background-cancel"); return; }
        unexpected++;
        return send({}, 503);
      }
      if (calls.has("restricted-detail")) {
        if (resumeReads !== 2 || !calls.has("stale-catalog") || calls.has("rechecked-private")) unexpected++;
        calls.add("rechecked-private");
        await new Promise(r => setTimeout(r, switchDuringCheck ? 9000 : 5000));
        if (res.destroyed) { calls.add("cancelled-check"); unexpected++; return; }
      } else {
        if (resumeReads !== 1) unexpected++;
        calls.add("restricted-detail");
      }
      return send({result:{...work,assetKey:"ordinary",metadata:{...work.metadata,accessGroups:["bl"]}}});
    }
    if (delayedSite && path === "/api/library-assets/private" && calls.has("stale-catalog")) {
      if (calls.has("rechecked-public")) unexpected++;
      calls.add("rechecked-public");
      return send({result:{...work,assetKey:"private",title:"恢复公开",metadata:{...work.metadata,accessGroups:[]}}});
    }
    if (delayedSite && path === "/api/member/progress") {
      if (req.method !== "GET" || ++resumeReads > 3 || (resumeReads >= 2 && !calls.has("restricted-detail"))) { unexpected++; return send({}, 403); }
      const entry = (id, name) => ({id, name, assetKey:id, line:"domestic", seconds:5, duration:24});
      return send({revision:"late", entries:[entry("private","限定片名"),entry("ordinary","普通电影"),entry("other","其他电影")]});
    }
    if (delayedSite && path === "/api/browse-assets") {
      if (switchDuringCheck && url.searchParams.has("channel")) {
        if (!calls.has("rechecked-private") || calls.has("rechecked-public")) unexpected++;
        calls.add("switch-pending");
        return send({results:[{...work,assetKey:"different",title:"电影频道"}]});
      }
      if (calls.has("late-catalog")) {
        calls.add("stale-catalog");
        return send({results:[{...work,assetKey:"ordinary",publicId:"ordinary",title:"旧列表"},
          {...work,assetKey:"private",publicId:"private",title:"恢复公开"},
          {...work,assetKey:"other",title:"其他电影"}]});
      }
      for (let i = 0; i < 120 && !resumeReads && !res.destroyed; i++) await new Promise(r => setTimeout(r, 100));
      if (!resumeReads) unexpected++;
      await new Promise(r => setTimeout(r, 3500));
      calls.add("late-catalog");
      return send({results:[{...work,assetKey:"private",metadata:{...work.metadata,accessGroups:["bl"]}},
        {...work,assetKey:"ordinary",title:"普通电影"},{...work,assetKey:"other",title:"其他电影"}]});
    }
    if (scopeOnlyChange && path === "/api/member/progress") {
      if (req.method !== "GET") { unexpected++; return send({}, 403); }
      calls.add(calls.has("lost-shorts") ? "history-after" : "history-before");
      const row = (assetKey, id, name) => ({assetKey, id, name, line:"domestic", seconds:5, duration:24});
      return send({revision:"scope-1", extraAssetKeys:["site-only"], entries:[
        row(work.assetKey, "demo/first", "Hidden 本机短剧"),
        row("site-only", "remote-short", "Hidden 站点短剧"),
        row("scope-film", "remote-film", "普通电影 Ocean")
      ]});
    }
    if (syncCheck && path === "/api/member/progress") {
      if (req.method === "POST" && req.headers["x-wwpdw-csrf-token"] !== csrfToken) return send({}, 403);
      const memberId = viewers.get(cookie).member.id;
      if (syncCycle) {
        cycleRequests.push(req.method);
        const expected = ["GET", "GET", "GET", "GET", "POST", "GET"];
        if (req.method !== expected[cycleRequests.length - 1]) { unexpected++; return send({}, 409); }
        const key = "progress:v1:" + memberId;
        if (cycleRequests.length <= 2) await syncStore.write(key, {revision:randomUUID(), entries:[{
          assetKey:work.assetKey, publicId:work.publicId, name:work.title, episode:"第一集",
          id:"demo/episode", line:"international", seconds:cycleRequests.length === 1 ? 6 : 15, duration:24
        }]}, (await syncStore.read(key))?.etag);
      }
      if (resumeCheck) {
        if (req.method !== "GET") { resumeWrites++; return send({}, 403); }
        resumeReads++;
        if (resumeOnly ? resumeMembers.has(memberId) && !seeded.has(memberId) : !seeded.size) {
          seeded.add(memberId);
          const record = {assetKey:work.assetKey, publicId:work.publicId, name:work.title,
            line:"international", seconds:13, duration:24};
          await syncStore.write("progress:v1:" + memberId, { revision: randomUUID(), entries: [
            {...record, id:"demo/next", episode:"第二集"},
            {...record, id:"demo/missing", episode:"已下架", seconds:3780, duration:7200},
            {...record, id:"demo/episode", episode:"第一集", seconds:4}
          ] });
        }
      }
      if (mixedProgress) {
        if (req.method === "GET") {
          conflictReads++;
          if (changedAfterAck && conflictReads === 5) {
            const scope = "progress:v1:" + memberId;
            const {value, etag} = await syncStore.read(scope);
            await syncStore.write(scope, {...value, revision:randomUUID(), entries:value.entries.map(entry =>
              entry.id === "demo/part-97" ? {...entry, seconds:21} : entry)}, etag);
          }
          if (conflictReads === 1 || conflictReads === 3) {
            const scope = "progress:v1:" + memberId;
            const etag = (await syncStore.read(scope))?.etag;
            await syncStore.write(scope, {revision:randomUUID(), entries:[96,97].map(n => ({
              assetKey:work.assetKey, publicId:work.publicId, name:work.title, episode:"第 " + n + " 集",
              id:"demo/part-" + n, line:"international", seconds:n === 96 ? 15 : (conflictReads === 1 ? 16 : 19), duration:24
            }))}, etag);
          }
        } else {
          conflictWrites++;
          if (conflictReads !== 3 + conflictWrites) unexpected++;
          if (retryChoices && !lostProgressAck && conflictWrites === 1) {
            req.resume();
            return send({}, 503);
          }
        }
      }
      if (syncedRemoval) {
        const scope = "progress:v1:" + memberId;
        if (req.method === "GET") {
          if (retryRecentSync && conflictReads === 1 && !calls.has("recent-sync-unavailable")) {
            calls.add("recent-sync-unavailable");
            return send({}, 503);
          }
          conflictReads++;
          if (conflictReads <= 2) {
            const etag = conflictReads === 1 ? undefined : (await syncStore.read(scope)).etag;
            await syncStore.write(scope, {revision: randomUUID(), entries: [{
              assetKey: work.assetKey, publicId: work.publicId, name: work.title, episode: "第一集",
              id: "demo/episode", line: "international", seconds: conflictReads === 1 ? 5 : 9, duration: 24
            }]}, etag);
          }
        } else {
          conflictWrites++;
          if (conflictReads < 4) unexpected++;
        }
      }
      if (compareProgress) {
        if (revokeAdoption) console.log("Progress during revocation", {detailAttempts, checkedLogins, revoked: calls.has("adoption-revoked")});
        if (req.method === "GET") {
          if (siteProgressHold) {
            progressAttempts++;
            if (Date.now() < adoptionReady) unexpected++;
            if (progressAttempts === 1 || progressAttempts === 3) {
              adoptionReady = Date.now() + 6000;
              res.setHeader("Retry-After", "6");
              return send({}, progressAttempts === 1 ? 503 : 429);
            }
          }
          conflictReads++;
          if (conflictReads <= 2) {
            const scope = "progress:v1:" + memberId;
            const etag = conflictReads === 1 ? undefined : (await syncStore.read(scope)).etag;
            await syncStore.write(scope, { revision: randomUUID(), entries: [{
              assetKey:work.assetKey, publicId:work.publicId, name:work.title, episode:"第 97 集",
              id:"demo/part-96", line:"international", seconds:conflictReads === 1 ? 16 : 19, duration:24
            }] }, etag);
            if (cancelSiteAdoption && conflictReads === 2) {
              await new Promise(resolve => {
                const timer = setTimeout(resolve, 8000);
                res.once("close", () => { clearTimeout(timer); resolve(); });
              });
              if (res.destroyed) { cancelledProgressReads++; return; }
              unexpected++;
            }
          }
        } else {
          conflictWrites++;
          if (!keepLocal || conflictReads < 3) unexpected++;
        }
      }
      if (restrictedConflict) {
        if (req.method !== "GET") unexpected++;
        if (!seeded.has(memberId)) {
          seeded.add(memberId);
          await syncStore.write("progress:v1:" + memberId, {revision:randomUUID(), extraAssetKeys:[work.assetKey],
            entries:[{assetKey:work.assetKey, name:"受限片名", episode:"受限集名", id:"demo/first",
              line:"domestic", seconds:17, duration:24},
              {assetKey:"ordinary", name:"普通影片", id:"film-one", line:"domestic", seconds:7, duration:24}]});
        }
      }
      if (mergedSite) {
        if (req.method !== "GET") unexpected++;
        mergedReads++;
        if (mergedReads <= 3) {
          seeded.add(memberId);
          const scope = "progress:v1:" + memberId;
          const etag = (await syncStore.read(scope))?.etag;
          await syncStore.write(scope, {revision:randomUUID(), entries:[{
            assetKey:work.assetKey, publicId:work.publicId, name:work.title,
            episode:mergedReads === 1 ? "其他版本" : "第二集",
            id:"demo/next", line:"domestic", seconds:6, duration:mergedReads === 2 ? 35 : 24
          }]}, etag);
        }
      }
      if (remoteFilter) {
        if (req.method !== "GET") unexpected++;
        if (!seeded.has(memberId)) {
          seeded.add(memberId);
          const base = {line:"domestic", seconds:7, duration:24};
          await syncStore.write("progress:v1:" + memberId, {revision:randomUUID(), extraAssetKeys:["short"],
            entries:[{...base, assetKey:"short", name:"短剧", id:"episode-one"},
              {...base, assetKey:"movie", name:"普通影片", id:"film-one"}]});
        }
      }
      if (syncedChapter) {
        if (req.method === "POST") unexpected++;
        if (syncedIntro && req.method === "GET" && (!seeded.has(memberId) || (detailAttempts && !introAdvanced && (!restartIntro || checkedLogins === 2)))) {
          introAdvanced = seeded.has(memberId);
          seeded.add(memberId);
          await syncStore.write("progress:v1:" + memberId, { revision: randomUUID(), entries: [{
            assetKey:work.assetKey, publicId:work.publicId, name:work.title, episode:relabeledIntro && introAdvanced ? "第 2 集" : "第 1 集",
            id:"demo/first", line:"international", seconds:introAdvanced ? 15 : 9, duration:24
          }] }, (await syncStore.read("progress:v1:" + memberId))?.etag);
        } else if (!seeded.has(memberId)) {
          seeded.add(memberId);
          await syncStore.write("progress:v1:" + memberId, { revision: randomUUID(), entries: [{
            assetKey:work.assetKey, publicId:work.publicId, name:work.title, episode:"第 26 集 · 旧标题",
            id:"demo/episode", line:"international", seconds:16, duration:24
          }] });
        }
      }
      if (autoCheck && !seeded.has(memberId)) {
        seeded.add(memberId);
        await syncStore.write("progress:v1:" + memberId, { revision: randomUUID(), entries: [{
          assetKey: work.assetKey, publicId: work.publicId, name: work.title, episode: "第一集",
          id: "demo/episode", line: "international", seconds: hourCheck ? 3598 : 2, duration: hourCheck ? 3624 : 24
        }, ...(nextResume ? [{
          assetKey: work.assetKey, publicId: work.publicId, name: work.title, episode: "第二集",
          id: "demo/next", line: "domestic", seconds: 13, duration: 24
        }] : [])] });
      }
      if (retryCheck && req.method === "POST" && !interruptedUpload) {
        interruptedUpload = true;
        req.resume();
        return send({}, 503);
      }
      if (lostProgressAck && req.method === "POST" && conflictWrites === 1) {
        const sink = new ServerResponse(req);
        try {
          await syncHandler(req, sink, { role: "member", memberId }, syncStore);
          if (sink.statusCode !== 200 || !sink.writableEnded) unexpected++;
        } finally {
          sink.destroy();
        }
        return send({}, 503);
      }
      if (limitedReceivers.has(cookie)) {
        const saved = await syncStore.read("progress:v1:" + memberId);
        if (req.method !== "GET" || saved?.value.extraAssetKeys?.[0] !== work.assetKey) unexpected++;
        calls.add("limited-read");
      }
      await syncHandler(req, res, { role: "member", memberId }, syncStore);
      if (syncCycle && req.method === "POST") {
        cycleSavedCount = (await syncStore.read("progress:v1:" + memberId))?.value.entries.length;
      }
      if (syncedRemoval) {
        const {value} = await syncStore.read("progress:v1:" + memberId);
        remainingAfterRemoval = value.entries.length;
        if (!conflictWrites && conflictReads >= 2 && value.entries[0]?.seconds !== 9) unexpected++;
      }
      if (compareProgress) {
        const {value} = await syncStore.read("progress:v1:" + memberId);
        finalProgress = value.entries[0]?.seconds;
        if (value.entries.length !== 1 || value.entries[0]?.id !== "demo/part-96") unexpected++;
      }
      if (mixedProgress) {
        const {value} = await syncStore.read("progress:v1:" + memberId);
        mixedResult = Object.fromEntries(value.entries.map(e => [e.id, e.seconds]));
      }
      if (macStream) console.log("Progress", req.method, res.statusCode);
      if (req.method === "POST" && res.statusCode === 200) {
        const { value } = await syncStore.read("progress:v1:" + memberId);
        if (uploadShort && value.extraAssetKeys?.length === 1 && value.extraAssetKeys[0] === work.assetKey &&
            value.entries.length === 1 && value.entries[0].id === "demo/first") calls.add("stored-marker");
        if (hourCheck && value.entries.some(entry => entry.seconds < 3600 || Math.abs(entry.duration - 3624) > 1))
          unexpected++;
        if (pairedSeries) {
          const entry = value.entries[0];
          console.log("Series save", entry?.episode, entry?.seconds, entry?.duration);
          if (seriesReceiving || value.entries.length !== 1 || entry?.id !== "demo/next" ||
              entry.episode !== "第二集" || entry.duration !== 24 || value.extraAssetKeys?.length) unexpected++;
          seriesSeconds = entry?.seconds;
        }
        if (pairedTest) {
          if (pairedHistory) historyWrites.push(value.entries.map(entry => entry.id));
          else if (value.entries.some(entry => entry.id !== "demo/part-96")) unexpected++;
          swipeWrites.push(value.entries.map(entry => entry.seconds));
        }
        const history = synced.get(memberId) ?? [];
        history.push(value.entries.length);
        synced.set(memberId, history);
      }
      return;
    }
    if ((castDisclosure || dockReplacement || dockReplaceRetry) && path === "/api/library-assets/w_456")
      return send({result:{...alternateMovie,variants:[{assetKey:"demo/next",label:"正片"}]}});
    const key = "demo/episode";
    const line = "international";
    if (path === "/api/library-assets/w_123") {
      if (castDisclosure) {
        const source = process.env.TEST_RUNNER_WWP_ARRAY_CREDITS;
        const names = ["许星","江月","苏远","方海","顾晨","Evans, Jr.","林晚","程云","夏晓","秋禾","江河","林雪"];
        const credits = source === "structured" ? {
          people:[" "], display:{directorLine:"N/A"},
          credits:[{department:"directing", name:"林川"}, {department:"directing",name:" ",originalName:"许晴"}],
          work:{credits:[null, {department:"writing",name:"编剧"}, {department:"acting",name:42},
            ...names.map((name,order) => ({department:"acting",personId:String(order),name,order})).reverse(),
            {department:"acting",personId:"0",name:"重复出演"}]},
        } : source === "omdb" ? {
          credits:"invalid", people:42, external:{omdb:{directors:["林川",null,"许晴"],actors:[false,...names]}},
        } : source === "1" ? {
          people:["许星","江月","苏远","方海","顾晨","Evans, Jr.","林晚","程云","","夏晓","秋禾","江河","林雪"],
          directors:["林川"," 许晴 "], display:{directorLine:" ",castLine:" / "},
        } : {
          people:["旧名单"], display:{directorLine:"林川 / 许晴",castLine:"旧展示名"},
          work:{display:{directorLine:"  ",castLine:" 许星 / 江月 / 苏远 / 方海 / 顾晨 / Evans, Jr. / 林晚 / 程云 / 夏晓、秋禾 | 江河 / / 林雪 "}},
        };
        return send({result:{...work, summary:"冬夜的湖面", metadata:{...work.metadata, kind:"movie", ...credits},
          variants:[{assetKey:key,label:"正片",metadata:{durationSeconds:24}}]}});
      }
      if (movieVersions) {
        const cut = {edition:"院线版", durationSeconds:24, resolution:"1080p"};
        return send({result:{...work, metadata:{...work.metadata, kind:"movie",
          directors:["林川"], people:["许星","江月","苏远","方海","顾晨","叶明","林晚","程云"],
          description:"极夜来临前，湖边的观测站收到了一段来自冰面下的信号。"}, variants:[
          {assetKey:key, label:"院线 1080p", metadata:cut},
          {assetKey:"demo/next", label:"院线 4K", metadata:{...cut, resolution:"2160p",videoDynamicRange:"HDR10",videoCodec:"HEVC",audioLanguages:["en"]}},
          {assetKey:"demo/director", label:"导演剪辑", metadata:{...cut, edition:"导演剪辑版"}}
        ].filter(row => !removedCut || checkedLogins < 2 || row.assetKey !== "demo/next")}});
      }
      if (privateSearchSwitcher) {
        const metadata = {...work.metadata,catalogSection:"extras",accessGroups:["bl"],directors:["专区导演"]};
        return send({result:{...work,metadata,variants:[{assetKey:key,label:"第一集"}]}});
      }
      if (parentGate && checkedLogins === 2) {
        if (!calls.has("private-page") || calls.has("private-lookup")) unexpected++;
        calls.add("private-lookup");
      }
      if (hiddenUpgrade && checkedLogins > 1) {
        if (!calls.has("different-first-page")) unexpected++;
        calls.add("hidden-detail");
      }
      if (offPage) {
        calls.add("details-" + checkedLogins);
        const metadata = {...work.metadata, catalogSection:"extras", accessGroups:checkedLogins === 3 ? ["bl"] : []};
        return send({result:{...work, metadata, variants:[{assetKey:key,label:"第一集",metadata:{durationSeconds:24}}]}});
      }
      if (siteAdoptionRetry) {
        detailAttempts++;
        console.log("Adoption detail", {detailAttempts, conflictReads, grants:requestedEpisodes.length});
        if (Date.now() < adoptionReady) unexpected++;
        if (detailAttempts === 2) {
          adoptionReady = Date.now() + 6000;
          res.setHeader("Retry-After", "6");
          return send({}, 503);
        }
        if (detailAttempts === 4) return interruptResponse(res);
      }
      if (quickResume) {
        detailAttempts++;
        if (quickDelay && detailAttempts === 2) {
          quickReady = Date.now() + 8000;
          res.setHeader("Retry-After", "8");
          return send({}, 429);
        }
        if (quickDelay && Date.now() < quickReady) unexpected++;
        if (detailAttempts === 3 || detailAttempts === 4) {
          await new Promise(resolve => setTimeout(resolve, detailAttempts === 3 ? 4500 : 11000));
        }
      }
      if (syncedChapter || reopenTruncated) detailAttempts++;
      if (resumeAccess) {
        detailAttempts++;
        if (detailAttempts === 2) return send({}, 403);
        if (detailAttempts === 3) return send({}, 404);
        if (detailAttempts >= 4) {
          const attempt = detailAttempts;
          await new Promise(resolve => {
            const timer = setTimeout(resolve, 24000);
            res.once("close", () => { clearTimeout(timer); resolve(); });
          });
          if (res.destroyed) { cancelledDetails++; return; }
          if (attempt !== 6) unexpected++;
        }
      }
      if (blCheck) {
        const variants = [
            {assetKey:"demo/first",label:"第一段",metadata:{episodeNumber:1}},
            {assetKey:key,label:"第二段",metadata:{durationSeconds:24,chapters:[
              {episodeNumber:27,title:"湖心",startSeconds:11.5,endSeconds:22.5},
              {episodeNumber:26,startSeconds:0},
              {episodeNumber:28,startSeconds:26}
            ]}},
            {assetKey:"demo/end",label:"尾声",metadata:{episodeNumber:29,chapters:[{episodeNumber:30,startSeconds:1e30}]}}
          ];
        if (!catalogOnly || process.env.WWP_BL_AUTO === "1") {
          variants[0].metadata = {durationSeconds:24, chapters:[{episodeNumber:1,startSeconds:3, title:privateRecovery ? "隐私校验集名" : undefined}]};
          variants.unshift(variants.pop());
          if (longShortPicker) {
            variants.length = 0;
            for (let n = 1; n <= 120; n++) {
              if ((episodeSwitch || missingShort || chapterSwipe) && n === 97) continue;
              if ((episodeSwitch || missingShort || chapterSwipe) && n === 96) {
                variants.push({assetKey:"demo/part-96", label:"第 96–97 集", metadata:{
                  durationSeconds:reopenTruncated && detailAttempts >= 4 ? 56 : 48, chapters:[{episodeNumber:96,startSeconds:0,endSeconds:explicitChapterStop ? 8.5 : rotatedChapterTime ? 11 : undefined},{episodeNumber:97,endSeconds:backwardChapterStop ? 21 : undefined,startSeconds:chapterSwipe || reopenMerged || pausedEpisodeSwitch ? 11.5 : 26}]
                }});
                continue;
              }
              variants.push({assetKey:"demo/part-" + n, label:"第 " + n + " 集", metadata:{episodeNumber:n}});
            }
          }
        }
        return send({result:{...work, title:privateRecovery ? "隐私校验片名" : work.title, metadata:{...work.metadata,catalogSection:"extras",accessGroups:mixedChannels || stopRefresh ? [] : ["bl"]}, variants}});
      }
      if (resumeCheck && seeded.has(viewers.get(cookie).member.id) && !movedMembers.has(viewers.get(cookie).member.id)) {
        // Another device advances the first episode while this client still has the list open.
        const scope = "progress:v1:" + viewers.get(cookie).member.id;
        const {value, etag} = await syncStore.read(scope);
        const entries = value.entries.map(row => row.id === key ? {...row, seconds:8} : row);
        await syncStore.write(scope, {revision:randomUUID(), entries}, etag);
        movedMembers.add(viewers.get(cookie).member.id);
        movedProgress = true;
      }
      if (specsSessions.has(cookie)) {
        calls.add("specs");
        return send({result: {...work, variants: [
          {assetKey: key, label: "原始版本 A", metadata: {edition:"院线版", resolution:"1080p", videoCodec:"HEVC",
            audioLanguages:["zh-Mandarin"], subtitleLanguages:["zh-Hans", "en"], approximateSizeGb: 2.457}},
          {assetKey:"demo/next", label:"原始版本 B", metadata: {edition:"导演剪辑版", resolution:"2160p",
            videoDynamicRange:"HDR10", audioLanguages:["en"], noSubtitles:true, subtitleLanguages:["zh-Hans"], exactByteSize:4740000000}},
          {assetKey:"demo/extra", label:"幕后花絮"}
        ]}});
      }
      // When resuming, the original episode is no longer first in the catalog.
      const variants = [{assetKey: key, label: "第一集", metadata: {durationSeconds: useHourSample ? (playingDuration ?? 3624) : 24, chapters: [
        {episodeNumber: 2, title: "湖心", startSeconds: 11.5},
        {episodeNumber: 1, title: "序幕", startSeconds: 0},
        {episodeNumber: 3, startSeconds: 19},
        {episodeNumber: 4, title: "越界", startSeconds: 60},
        {episodeNumber: 2, title: "重复", startSeconds: 13},
        {episodeNumber: 0, startSeconds: -1}, null, {episodeNumber: "bad"}
      ]}}];
      if (viewers.get(cookie).attempt >= 3) variants.unshift({assetKey: "demo/alternate", label: "特别篇"});
      if (largeSeries) {
        const specs = {resolution:"2160p", videoDynamicRange:"HDR10", videoCodec:"HEVC",
          audioLanguages:["英语","普通话"], subtitleLanguages:["简体中文","英语"], durationSeconds:24};
        variants[0].metadata = specs;
        variants.push({assetKey:"demo/next", label:"第二集", metadata:{...specs, resolution:"1080p"}});
        return send({result:{...work, metadata:{...work.metadata, kind:"series"}, variants}});
      }
      if (androidUHD || replaceReconnect || resumeCheck || stepsCheck || reviewNext || (!catalogOnly && !mac && variants.length > 1)) {
        if (process.env.TEST_RUNNER_WWP_PICK_EPISODE === "1")
          variants.push({assetKey: "demo/bonus", label: "特别篇"});
        if (process.env.TEST_RUNNER_WWP_LONG_SERIES === "1") {
          for (let index = 1; index <= 80; index++)
            variants.push({assetKey: "demo/extra-" + index, label: "花絮 " + index});
        }
        variants.push({assetKey: "demo/next", label: "第二集"});
        if (androidUHD || process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSeriesVersions")) {
          variants[0].metadata = {episodeNumber:1, resolution:"1080p", durationSeconds:24};
          variants[1].metadata = {episodeNumber:2, resolution:"1080p", durationSeconds:24};
          variants.splice(1, 0, ...[1, 2].map(n => ({assetKey:"demo/high-" + n, label:"UHD " + n,
            metadata:{episodeNumber:n, resolution:"2160p", durationSeconds:24}})));
          // Put the lower resolution first for episode 2 to detect a blind "next file" jump.
          if (uhdSeries) {
            [variants[2], variants[3]] = [variants[3], variants[2]];
            if (process.env.TEST_RUNNER_WWP_INTERLEAVE_SERIES === "1")
              [variants[1], variants[2]] = [variants[2], variants[1]];
            if (process.env.TEST_RUNNER_WWP_SEASON_SERIES === "1") {
              for (const file of variants) file.label = "S02E0" + file.metadata.episodeNumber;
              if (process.env.TEST_RUNNER_WWP_CHINESE_SEASON === "1") {
                for (const file of variants) {
                  if (file.assetKey === "demo/high-1") file.label = "第二季第一集";
                  if (file.assetKey === "demo/next") file.label = "第２季 第２話";
                }
              }
              variants.splice(1, 0, {assetKey:"demo/other-season", label:"S01E02",
                metadata:{episodeNumber:2, resolution:"4K", durationSeconds:24}});
            }
            if (process.env.TEST_RUNNER_WWP_SPECIAL_SERIES === "1")
              variants.push({assetKey:"demo/special", label:"花絮"});
            const alias = androidUHD ? "2160" : process.env.TEST_RUNNER_WWP_ALIAS_SERIES;
            if (alias === "1" || alias === "2160") variants.find(file => file.assetKey === "demo/high-2").metadata.resolution = alias === "1" ? "4k" : "2160";
          }
        }
        if (process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLegacySeriesGap")) {
          variants[0] = {assetKey:key, label:"第三集"};
          variants[1] = {assetKey:"demo/next", label:"S01E05"};
        }
        if (process.argv.includes("-only-testing:WWPUITests/OnlineTests/testSeriesGap")) {
          variants[0].metadata = {episodeNumber:3, durationSeconds:24};
          variants.at(-1).metadata = {episodeNumber:5, durationSeconds:24};
        }
        if (mergedBoundary || mergedPicker) {
          const merged = variants[0].metadata;
          merged.chapters = merged.chapters.filter(row => row?.title !== "重复");
          if (gapDockResume) merged.chapters.find(row => row?.episodeNumber === 2).endSeconds = 15;
          if (!mergedBoundary) merged.chapters.push({episodeNumber:3, startSeconds:singleMergedPicker ? 18 : 20});
          Object.assign(merged, {episodeNumber:1, episodeEndNumber:3});
          if (singleIntoMerged) variants[0].metadata = {episodeNumber:3, durationSeconds:24};
          variants.at(-1).metadata = {episodeNumber:4, episodeEndNumber:5, durationSeconds:24,
            chapters:[{episodeNumber:4,startSeconds:mergedBoundary ? 4 : 0},{episodeNumber:5,startSeconds:9}]};
          if (missingMerged) Object.assign(merged, {durationSeconds:48, chapters:[
            {episodeNumber:1,startSeconds:0}, {episodeNumber:2,startSeconds:11.5}, {episodeNumber:3,startSeconds:32}
          ]});
          // The corrected catalog restores episode 3 in the original 24-second file.
          if (crossMissing && requestedEpisodes.length >= 3) merged.chapters[2].startSeconds = 18;
          if (singleMergedPicker && !crossMissing && !truncatedAuto) variants.splice(1);
          if (previousMerged) variants.at(-1).metadata = {episodeNumber:4, durationSeconds:24};
        }
        return send({ result: { ...work, metadata: {...work.metadata, kind: "series"}, variants } });
      }
      return send({ result: { ...work, variants } });
    }
    if (specsSessions.has(cookie) && path.startsWith("/api/playback-admission/")) {
      calls.add("unexpected-admission");
      return send({}, 403);
    }
    if (path === "/api/playback-admission/demo/next") nextAdmissions++;
    if (path === "/api/assets/demo/next") return send({ playable: url.searchParams.get("line") === line });
    if (path === "/api/assets/" + key) return send({ playable: url.searchParams.get("line") === line });
    if (["POST", "DELETE"].includes(req.method) &&
      (req.headers.origin !== origin || req.headers["x-wwpdw-csrf-token"] !== csrfToken)) return send({}, 403);
    if (path === "/api/playback-diagnostic" && req.method === "POST") {
      let raw = "";
      for await (const chunk of req) raw += chunk;
      const data = JSON.parse(raw);
      if ((chapterStopRetry || stalledJump || refreshBuffer || pauseMidstream || resumeReconnect || renewAddress) && !mac) {
        const observedFields = new Set(["assetKey", "playbackSessionId", "attempt", "event", "retryKind",
          "currentTime", "bufferedEnd", "sourceHost", "errorCode", "sourceErrorCode", "failureReason",
          "sourceHttpStatus", "observedBitrate", "indicatedBitrate", "bytesTransferred"]);
        if (!validPlaybackSession(data.playbackSessionId) || !Number.isInteger(data.attempt) ||
            Object.keys(data).some(key => !observedFields.has(key)) ||
            data.sourceHost?.includes("/") || raw.includes("?sig=")) {
          unexpected++;
          return send({}, 400);
        }
        nativePlaybackDiagnostics.push(data);
      }
      return send({ok: true}, 202);
    }
    if (path === "/api/direct-download" && req.method === "POST") {
      let raw = "";
      for await (const chunk of req) raw += chunk;
      const data = JSON.parse(raw);
      if (pinCheck) console.log("PIN fixture grant", data.assetKey, data.attempt);
      if (blRestart && [2, 4].includes(checkedLogins)) unexpected++;
      if (limitedReceivers.has(cookie)) unexpected++;
      if (quickDelay && detailAttempts !== [1, 3][requestedEpisodes.length]) unexpected++;
      if (!quickDelay && quickResume && detailAttempts > 2) unexpected++;
      if (resumeAccess && ![1, 6].includes(detailAttempts)) unexpected++;
      const expectedKey = pendingShort ? key : castDisclosure || largeSecond || (replaceReconnect && nativePlaybackGrants.length === 2) ? "demo/next" : (dockReplacement || (dockReplaceRetry && nativePlaybackGrants.length === 3)) && requestedEpisodes.length === 1 ? "demo/next" : pinUpgrade || privateRecovery ? "demo/first" : expectedSeries ? expectedSeries[requestedEpisodes.length] : longShortPicker ? longShortKeys[requestedEpisodes.length] : macShortAutoplay ? macShortKeys[requestedEpisodes.length] :
        blCheck && (!catalogOnly || process.env.WWP_BL_AUTO === "1") ? mobileShortKeys[requestedEpisodes.length] :
        blCheck && (!catalogOnly || process.env.WWP_BL_NEXT === "1") && requestedEpisodes.length === 4 ? "demo/end" :
        blCheck && (!catalogOnly || switchShorts) && requestedEpisodes.length === 1 ? "demo/first" : resumeCheck || (nextPlayback && directPaths.size === initialRequests) ? "demo/next" : key;
      if ((chapterStopRetry || stalledJump || refreshBuffer || pauseMidstream || resumeReconnect || renewAddress) && !mac) {
        nativePlaybackGrants.push({id: data.playbackSessionId, attempt: data.attempt});
        if (req.headers["x-request-id"] !== "wwp-playback:" + data.playbackSessionId?.toLowerCase() + ":" + data.attempt)
          unexpected++;
      }
      const validFields = Object.keys(data).every(key => ["assetKey", "playbackSessionId", "attempt"].includes(key));
      const validMetadata = data.playbackSessionId === undefined
        ? data.attempt === undefined : validPlaybackSession(data.playbackSessionId) && Number.isInteger(data.attempt) && data.attempt > 0;
      if (!validFields || !validMetadata || data.assetKey !== expectedKey || !viewers.get(cookie).member.canPlay) {
        unexpected++;
        return send({},403);
      }
      if (cancelDockAuto && data.assetKey === "demo/next") {
        grantAttempts++;
        if (grantAttempts === 1) {
          await new Promise(resolve => setTimeout(resolve, 5000));
          if (reopenDockAuto && grantAttempts !== 2) unexpected++;
          if (res.destroyed) { abortedGrants++; return; }
        }
      }
      if (dockAuto && data.assetKey === "demo/next") await new Promise(resolve => setTimeout(resolve, 4000));
      if (disconnectGrant(data.attempt)) return interruptResponse(res);
      if (privateRecovery) {
        nativePlaybackGrants.push({id: data.playbackSessionId, attempt: data.attempt});
        if (nativePlaybackGrants.length === 1) return interruptResponse(res);
      }
      if (chapterRetry) {
        nativePlaybackGrants.push({id:data.playbackSessionId, attempt:data.attempt});
        if (chapterConnectionLost && (nativePlaybackGrants.length === 2 || (repeatedDisconnect && nativePlaybackGrants.length === 3))) {
          // Interrupt a grant response after the headers so the client cannot reuse a partial URL.
          return interruptResponse(res);
        }
        if (chapterRateLimit && nativePlaybackGrants.length === 2) {
          grantResumeAt = Date.now() + 9000;
          if (chapterServiceDelay) grantResumeAt = Math.ceil(grantResumeAt / 1000) * 1000;
          res.setHeader("Retry-After", chapterServiceDelay ? new Date(grantResumeAt).toUTCString() : "9");
          return send({}, chapterServiceDelay ? 503 : 429);
        }
        if (Date.now() < grantResumeAt) unexpected++;
        if (nativePlaybackGrants.length === 2) return send({}, 503);
      }
      if (dockRetryDisconnect && nativePlaybackGrants.length === 3) await new Promise(resolve => setTimeout(resolve, 3500));
      if (dockDelay && Date.now() < grantResumeAt) unexpected++;
      if (lockedFailure && nativePlaybackGrants.length === 2) {
        if (dockDelay) {
          if (dockPendingPause) await new Promise(resolve => setTimeout(resolve, 8000));
          grantResumeAt = Date.now() + 10000;
          if (dockServiceDelay) grantResumeAt = Math.ceil(grantResumeAt / 1000) * 1000;
          const clockOffset = 3600000;
          if (dockServiceDelay) res.setHeader("Date", new Date(Date.now() + clockOffset).toUTCString());
          if (!dockMissingRetryAfter) res.setHeader("Retry-After", dockServiceDelay ? new Date(grantResumeAt + clockOffset).toUTCString() : "10");
          return send({}, dockServiceDelay ? 503 : 429);
        }
        return send({}, 503);
      }
      if (grantHold) {
        grantAttempts++;
        if (grantAttempts === 2) {
          grantResumeAt = Date.now() + (grantHoldMissing ? 10000 : 18000);
          if (grantHoldDate) grantResumeAt = Math.ceil(grantResumeAt / 1000) * 1000;
          const clockOffset = macStream || process.argv.includes("--hold-skew") ? -3600000 : 0;
          if (grantHoldDate) res.setHeader("Date", new Date(Date.now() + clockOffset).toUTCString());
          if (!grantHoldMissing) res.setHeader("Retry-After", grantHoldDate ? new Date(grantResumeAt + clockOffset).toUTCString() : "18");
          return send({}, grantHoldDate ? 503 : 429);
        }
        if (grantAttempts >= 3) {
          waitMs = Date.now() - grantResumeAt;
          if (waitMs < 0) unexpected++;
        }
      }
      if (androidGrantDisconnect) {
        grantAttempts++;
        if (grantAttempts === 2) {
          blockedAt = Date.now();
          return interruptResponse(res);
        }
        if (grantAttempts === 3) {
          waitMs = Date.now() - blockedAt;
          if (androidRepeatDisconnect) return interruptResponse(res);
        }
      }
      if (macGrantDisconnect) {
        nativePlaybackGrants.push({id:data.playbackSessionId, attempt:data.attempt});
        if (nativePlaybackGrants.length === 2) return interruptResponse(res);
      }
      if (interruptedBackgroundGrant) {
        nativePlaybackGrants.push({id:data.playbackSessionId, attempt:data.attempt});
        if (nativePlaybackGrants.length === 1) {
          heldGrant = res;
          res.once("close", () => { if (heldGrant === res) heldGrant = undefined; });
          return;
        }
        if (data.attempt !== 2 || data.playbackSessionId !== nativePlaybackGrants[0].id) unexpected++;
        // Leave time to observe a fresh rate sample after the foreground transition.
        await new Promise(resolve => setTimeout(resolve, 3500));
      } else if (backgroundGrant) await new Promise(resolve => setTimeout(resolve, 7500));
      if (reconnect && !cancelReconnect && nativePlaybackGrants.length === 2 && ["pause", "heldReturn", "undo", "disconnect", "expandDisconnect", "expandUndo", "fullPause", "tapPause", "largePause"].includes(process.env.TEST_RUNNER_WWP_MINI_RECONNECT)) {
        await new Promise(resolve => setTimeout(resolve, process.env.TEST_RUNNER_WWP_MINI_RECONNECT === "largePause" ? 15000 : process.env.TEST_RUNNER_WWP_MINI_RECONNECT === "tapPause" ? 9500 : 6500));
      }
      if (privateFailure) { grantAttempts++; return interruptResponse(res); }
      if ((dockCancelRetry && nativePlaybackGrants.length === 3) || privateGrant || (slowGrant && (!renewAddress || nativePlaybackGrants.length < 4)) || (cancelReconnect && nativePlaybackGrants.length === 2)) {
        grantAttempts++;
        await new Promise(resolve => {
          const timeout = setTimeout(resolve, 24000);
          res.once("close", () => { clearTimeout(timeout); resolve(); });
        });
        if (res.destroyed) { abortedGrants++; return; }
      }
      if (accessCheck) {
        const status = accessStatuses[accessAttempts.length];
        accessAttempts.push(status);
        if (status === 401) sessions.delete(cookie);
        return send({error: "fixture-only"}, status ?? 500);
      }
      if (retryPlayer && directPaths.size === 2 && (rejectedRanges > 0 || blockedCount) && !failedRenewal) {
        if (seekHang) waitMs = Date.now() - blockedAt;
        failedRenewal = true;
        return send({}, 503);
      }
      if (pendingShort || (mergedPicker && !missingMerged && requestedEpisodes.length === (singleMergedPicker ? 0 : 1))) {
        await new Promise(resolve => setTimeout(resolve, 7500));
      }
      requestedEpisodes.push(data.assetKey);
      if (mergedPausedRetry && requestedEpisodes.length === 1) return send({}, 503);
      if (movieFailure && data.assetKey === "demo/director") {
        res.setHeader("Retry-After", "2");
        return send({}, 503);
      }
      if (qualityFailure && data.assetKey === "demo/high-1") {
        const delay = process.env.TEST_RUNNER_WWP_DOCK_QUALITY === "1" ? 9 : 4;
        grantResumeAt = Date.now() + delay * 1000;
        res.setHeader("Retry-After", String(delay));
        return send({}, 503);
      }
      if (qualityFailure && Date.now() < grantResumeAt) unexpected++;
      if ((exitPendingSeek || exitPausedBuffer) && directPaths.size === 1) {
        console.log({pendingAtReopen: pendingMedia});
        if (pendingMedia !== 0) unexpected++;
      }
      const base = "/direct/" + randomUUID();
      const segmented = segmentedRate && directPaths.size === 1;
      if (segmented) segmentedRoot = base + "/";
      const link = segmented ? segmentedRoot + "index.m3u8" : base + ".mp4";
      if (longSwipe && !process.argv.includes("--short-swipe") && !replaySample && !upgradeResume && directPaths.size) shorterLinks.add(link);
      directPaths.add(link);
      pathEpisode.set(link, data.assetKey);
      if (audioTimeout && directPaths.size === 3) expiredLinks.add(link);
      if (audioTimeout && directPaths.size === 4) waitMs = Date.now() - blockedAt;
      if (stalledJump && directPaths.size <= (repeatSwipe || rangeTimeout || blockedResume ? 2 : 1)) expiredLinks.add(link);
      if (renew && directPaths.size === 2) {
        if (process.env.WWP_RENEW_CHECK === "concurrent") expireAfterRead = link;
        else expiredLinks.add(link);
      }
      let address = link;
      if (redirectCheck) {
        const final = origin + link + "?sig=a%2Bb%2Fc%3D";
        address = "/signed/" + encodeURIComponent(final);
        const intermediate = "/go/" + randomUUID();
        redirects.set(decodeURIComponent(address), {location: intermediate, status: 302});
        redirects.set(intermediate, {location: final, status: 307});
      }
      return send({assetKey:data.assetKey, downloadUrl:origin + address, expiresAt:new Date(Date.now()+60000).toISOString()});
    }
    if (path === "/api/credit-preview" && req.method === "POST") {
      let raw = "";
      for await (const chunk of req) raw += chunk;
      const body = JSON.parse(raw);
      if (body.action === "playback" && body.line === line && body.assetKey === "demo/next") {
        nextPreviews++;
        return send({ ...body, credits: 7, unitSymbol: "🍀", canAfford: true, chargeable: true });
      }
      if (body.action !== "playback" || body.line !== line || body.assetKey !== key) return send({}, 400);
      const active = [...seats.values()].find(s => s.cookie === cookie);
      if (replayCheck && ++replayQuotes === 1) {
        return send({...body, credits:0, unitSymbol:"🍀", chargeable:false, canAfford:true,
          freeReason:"playback_replay", windowExpiresAt:new Date(Date.now() + (idleReplay ? 5000 : 10000)).toISOString()});
      }
      const credits = active?.changed ? 3 : 2;
      const remaining = active ? 18.75 : 19.75;
      return send({ ...body, credits, unitSymbol: "🍀", canAfford: true, chargeable: true,
        remaining, remainingAfter: remaining - credits });
    }
    if (path === "/api/playback-admission/" + key && url.searchParams.get("line") === line) {
      let ticketId = url.searchParams.get("ticket");
      if (!ticketId) {
        const viewer = viewers.get(cookie);
        viewer.attempt = (viewer.attempt ?? 0) + 1;
        ticketId = randomUUID();
        seats.set(ticketId, {cookie, changed: !macStream && !embeddedOnly && viewer.attempt === 2, queued: !embeddedOnly && (viewer.attempt === 1 || viewer.attempt === 3)});
      } else {
        if (seats.get(ticketId)?.cookie !== cookie) return send({}, 410);
        if (seats.get(ticketId).opened) heartbeats++;
        seats.get(ticketId).queued = false;
      }
      return send({ assetKey: key, ticketId, status: seats.get(ticketId).queued ? "queued" : "admitted", position: 1 });
    }
    if (path.startsWith("/api/playback-admission-ticket/") && req.method === "DELETE") {
      const id = path.split("/").at(-1);
      if (seats.get(id)?.cookie !== cookie) return send({}, 404);
      if (seats.get(id).queued) cancelled++;
      released++;
      seats.delete(id);
      return send({ok:true});
    }
    const ticket = url.searchParams.get("admission");
    const seat = seats.get(ticket);
    if (path === "/api/playback/" + key && req.method === "POST") {
      opened++;
      if (seat?.cookie !== cookie || seat.queued || seat.changed || url.searchParams.get("line") !== line) return send({}, 409);
      seat.opened = true;
      if (lostGrant) {
        res.writeHead(200, { "Content-Type": "application/json", "Content-Length": 128 });
        res.write('{"assetKey":');
        setTimeout(() => res.destroy(), 80);
        return;
      }
      const grant = randomUUID();
      streams.set(grant, ticket);
      if (hlsCheck) return send({assetKey: key, line, playbackUrl: `/api/hls/demo%2Fepisode/index.m3u8?grant=${grant}&admission=${ticket}`});
      return send({assetKey: key, line, playbackUrl: "/api/media/demo.mp4?grant=" + grant + "&admission=" + ticket});
    }
    if (hlsCheck && path.startsWith("/api/hls/demo/episode/")) {
      if (!seat || seat.cookie !== cookie || streams.get(url.searchParams.get("grant")) !== ticket) return send({},403);
      const part = path.split("/").at(-1);
      if (!/^(index[.]m3u8|init[.]mp4|segment-[0-9]{5}[.]m4s)$/.test(part)) return send({},404);
      const file = readFileSync(new URL("../../.local-data/android/hls-vod/" + part, import.meta.url));
      calls.add(part);
      if (part === "index.m3u8") {
        const manifest = file.toString().replace(/init[.]mp4|segment-[0-9]{5}[.]m4s/g, name => name + url.search);
        res.writeHead(200, {"Content-Type":"application/vnd.apple.mpegurl"});
        return res.end(manifest);
      }
      res.writeHead(200, {"Content-Type":"video/mp4", "Content-Length":file.length});
      return res.end(file);
    }
    if (path === "/api/media/demo.mp4") {
      if (!seat || seat.cookie !== cookie || streams.get(url.searchParams.get("grant")) !== ticket) return send({},403);
      return serveVideo();
    }
  }
  if (showcaseCheck || showcaseSessions.has(cookie)) {
    if (path === "/api/browse-assets" && !url.searchParams.has("channel"))
      return send({results: showcase, hasMore: false});
    if (path.startsWith("/api/library-assets/w_sample_")) {
      const result = showcase.find(film => path.endsWith("/" + film.publicId));
      if (result) { calls.add("showcase-detail"); return send({result}); }
    }
  }
  if (blCheck && (path === "/api/browse-assets" || path === "/api/search")) {
    if (!viewers.get(cookie)?.member.contentScopes?.includes("extras")) {
      if (url.searchParams.has("channel") || url.searchParams.has("includeExtras") || url.searchParams.has("section")) {
        unexpected++; return send({},403);
      }
      if (mixedChannels && path === "/api/search") {
        if (calls.has("lost-shorts") && !calls.has("logout")) {
          if (url.searchParams.get("q") !== "ocean" || calls.has("restored-movie-search")) unexpected++;
          calls.add("restored-movie-search");
        }
        calls.add("plain-search");
        if (calls.has("lost-shorts") && !calls.has("logout")) {
          // The first key was classified as a short before membership changed.
          // A stale search can omit that metadata. Keep the public movie distinct.
          return send({results:[{...work,title:"过期短剧结果"},
            {...work,assetKey:"public-ocean",publicId:"w_ocean",title:"普通搜索结果"}]});
        }
        return send({results:[{...work,title:"普通搜索结果"}]});
      }
      calls.add("plain-list");
      if (mixedZoneFixture) return send({results:[
        {...work,assetKey:"public-film",publicId:"public-film",title:"普通影片"},
        {...work,metadata:{...work.metadata,catalogSection:"extras",accessGroups:["bl"]}}
      ]});
      if (restrictedConflict || (blRestart && [2, 4, 6].includes(checkedLogins))) {
        calls.add("cinema-only");
        return send({results:[{...work, assetKey:"ordinary", title:"普通影片"}]});
      }
      return send({results:[work]});
    }
    if (mixedZoneFixture) {
      const searching = path === "/api/search";
      const extras = url.searchParams.get(searching ? "section" : "channel") === "extras";
      const mixed = viewers.get(cookie).member.vipTypes.includes("cinema");
      calls.add(mixed ? (searching ? "mixed-search" : extras ? "mixed-shorts" : "mixed-home")
        : searching ? "short-search" : extras ? "short-list" : "bl-home");
      if (searching && (url.searchParams.get("q") !== "lake" ||
          (!extras && url.searchParams.get("includeExtras") !== "true"))) unexpected++;
      const row = (assetKey, title, accessGroups) => ({...work, assetKey, publicId: assetKey, title,
        metadata: {...work.metadata, catalogSection: "extras", accessGroups}});
      return send({results: [
        row("ordinary", "普通短剧", []),
        windowsZones && mixed && searching ? work :
          {...work, metadata: {...work.metadata, catalogSection: "extras", accessGroups: ["bl"]}},
        row("adult", "限定成人片", ["adult"])
      ]});
    }
    if (process.argv.includes("-destination") && (pinCheck || !viewers.get(cookie).member.vipTypes.includes("cinema")) && path === "/api/browse-assets" && !url.searchParams.has("channel")) {
      calls.add("mixed-home");
      return send({results:[{...work, assetKey:"home", title:"普通电影"}]});
    }
    if (hiddenUpgrade && checkedLogins > 1) {
      if (checkedLogins !== (existingPin ? pinRestoreChecks : 4) || url.searchParams.get("channel") !== "extras") unexpected++;
      calls.add("different-first-page");
      return send({results:[{...work,assetKey:"other",publicId:"other",title:"新上架短剧",
        metadata:{...work.metadata,catalogSection:"extras",accessGroups:["bl"]}}]});
    }
    if (pinCooldown && viewers.get(cookie).member.vipTypes.includes("adult")) {
      calls.add("adult-list");
      return send({results:[{...work,metadata:{...work.metadata,catalogSection:"extras",accessGroups:["adult"]}}]});
    }
    if (zoneCheck) {
      calls.add("short-list");
      const short = (assetKey,title,accessGroups) => ({...work,assetKey,title,
        metadata:{...work.metadata,catalogSection:"extras",accessGroups}});
      if (path === "/api/search" && url.searchParams.get("q") === "nothing") {
        if (url.searchParams.get("section") !== "extras" || url.searchParams.has("includeExtras")) unexpected++;
        calls.add("private-no-match");
        return send({results:[short("ordinary","普通短剧",[])]});
      }
      if (privateSearchSwitcher && path === "/api/search" && url.searchParams.get("q") === "专区导演") {
        if (url.searchParams.get("section") !== "extras" || url.searchParams.has("includeExtras")) unexpected++;
        calls.add("private-credit");
        return send({results:[short("private-hit","专区匹配",["bl"]),short("adult-hit","受限片名",["adult"])]});
      }
      if (privateSearchSwitcher && path === "/api/search" && url.searchParams.get("q") === "hidden" &&
          !url.searchParams.has("section")) {
        if (url.searchParams.get("includeExtras") !== "true") unexpected++;
        calls.add("private-only-public-search");
        return send({results:[short("private-hit","专区匹配",["bl"]),short("adult-hit","受限片名",["adult"])]});
      }
      if (path === "/api/search" && url.searchParams.get("q") === "hidden") {
        if (url.searchParams.get("section") !== "extras" || url.searchParams.has("includeExtras")) unexpected++;
        calls.add("private-search");
        return send({results:[short("private-hit","专区匹配",["bl"]),short("ordinary","普通短剧",[])]});
      }
      // Only the parent gate test simulates a title moving off page after refresh.
      if (parentGate && checkedLogins === 2) {
        calls.add("private-page");
        return send({results:[short("privateAdult","其他分组",["BL","成人"]),short("other","新上架短剧",["bl"])]});
      }
      if (path === "/api/browse-assets" && url.searchParams.get("offset") === "0") {
        return send({hasMore:true,nextOffset:1,results:[short(work.assetKey,"专区剧集",["bl"])]});
      }
      return send({results:[
        ...(parentGate ? [
          short("blankGroup","异常分组",["public","　 "]),
          short("nullGroup","空值分组",null),
          short("invalidGroup","损坏分组",["bl",null]),
          short("scalarGroup","非数组分组","public"),
          short("blankPrivate","损坏专区",["bl"," "])
        ] : []),
        short(path === "/api/search" ? "ordinarySearch" : "ordinary","普通短剧",[]),short(work.assetKey,"专区剧集",["bl"]),
        short("privateAdult","其他分组",["BL","成人"])]});
    }
    if (viewers.get(cookie).member.vipTypes.includes("cinema")) {
      if (path === "/api/search" && !url.searchParams.has("section")) {
        if (mixedChannels && url.searchParams.get("q") === "lake" && !url.searchParams.has("includeExtras")) {
          calls.add("library-only-search");
          return send({results:[{...work,title:"仅影视搜索结果"},
            {...work,assetKey:"stray-short",title:"误入的短剧",metadata:{...work.metadata,catalogSection:"extras"}}]});
        }
        if (url.searchParams.get("includeExtras") !== "true") { unexpected++; return send({},400); }
        if (mixedChannels && url.searchParams.get("q") === "ocean") {
          calls.add("original-movie-search");
          if (scopeOnlyChange) return send({results:[
            {...work,assetKey:"scope-film",title:"电影搜索结果"},
            {...work,assetKey:"site-only",title:"旧版片目"}
          ]});
          return send({results:[{...work,title:"电影搜索结果"}]});
        }
        calls.add("mixed-search");
        if (mixedChannels) return send({results:[{...work,title:"综合搜索结果",
          metadata:{...work.metadata,catalogSection:"extras",accessGroups:mixedChannels || stopRefresh ? [] : ["bl"]}}]});
        return send({results:[work]});
      }
      if (path === "/api/browse-assets" && !url.searchParams.has("channel")) {
        if (stopRefresh && ++refreshAttempts > 1) {
          await new Promise(resolve => {
            const timer = setTimeout(resolve, 20000);
            res.once("close", () => { clearTimeout(timer); resolve(); });
          });
          if (res.destroyed) { cancelledShorts++; return; }
          unexpected++;
          return send({results:[{...work,assetKey:"stale"}]});
        }
        calls.add("mixed-home");
        return send({results:[work]});
      }
      if (path === "/api/search") {
        if (url.searchParams.has("includeExtras")) { unexpected++; return send({},400); }
        calls.add("mixed-short-search");
      } else calls.add("mixed-shorts");
    }
    const search = path === "/api/search";
    if (search ? url.searchParams.get("section") !== "extras" :
        url.searchParams.get("channel") !== "extras" || url.searchParams.get("view") !== "recent") {
      unexpected++; return send({}, 400);
    }
    if (slowShortCatalog) {
      const attempt = ++shortRequests;
      if (attempt === 1) return send({}, 503);
      await new Promise(resolve => {
        const timer = setTimeout(resolve, 24000);
        res.once("close", () => { clearTimeout(timer); resolve(); });
      });
      if (res.destroyed) { cancelledShorts++; return; }
      if (attempt !== 3) unexpected++;
    }
    calls.add(search ? "short-search" : "short-list");
    if (mixedChannels) {
      const film = {...work,assetKey:"stray-film",title:"误入的电影",metadata:{...work.metadata,catalogSection:"library"}};
      const legacy = {...work,assetKey:"legacy-film",title:"未标注的电影",metadata:{...work.metadata,catalogSection:undefined}};
      if (search && url.searchParams.get("q") === "ocean") {
        calls.add("no-short-match");
        return send({results:[film,legacy]});
      }
      return send({results:[film,legacy,{...work,title:search ? "短剧搜索结果" : work.title,
        metadata:{...work.metadata,catalogSection:"extras",accessGroups:[]}}]});
    }
    return send({results:[{...work, title:privateRecovery ? "隐私校验片名" : stopRefresh ? "普通短剧" : work.title, metadata:{...work.metadata, catalogSection:"extras", accessGroups:mixedChannels || stopRefresh ? [] : ["bl"]}}]});
  }
  if (zoneShelf && path === "/api/browse-assets") {
    const area = url.searchParams.get("channel") === "extras";
    if (!area && zoneShelfReads >= 4) {
      // Simulate an old public catalog arriving after the shelf changed classifications.
      const stale = ["home","private","adult","unknown","safe"].map(assetKey => ({
        ...work, assetKey, title:assetKey, metadata:{...work.metadata,accessGroups:[]}
      }));
      return send({results:stale});
    }
    if (!area) {
      const cursor = url.searchParams.get("offset");
      shelfOffsets.push(cursor);
      if (cursor !== "0" && url.searchParams.get("revision") !== "shelf-v1") unexpected++;
      const pages = {0:["home",[]], 1:["private",["bl"]], 2:["safe-next",[]],
        3:["adult",["adult"]], 4:["safe-last",[]], 5:["safe-last",[]], 6:["private",["bl"]],
        7:["adult",["adult"]], 8:["unknown",["future-group"]], 9:["safe-final",[]]};
      if (!Object.hasOwn(pages, cursor)) { unexpected++; return send({}, 400); }
      const [assetKey, accessGroups] = pages[cursor];
      return send({catalogRevision:"shelf-v1",hasMore:cursor !== "9",nextOffset:Number(cursor)+1,
        results:[{...work,assetKey,title:assetKey,metadata:{...work.metadata,accessGroups}}]});
    }
    return send({results:[{...work,assetKey:"private",metadata:{...work.metadata,accessGroups:["bl"]}}]});
  }
  if (offPage && path === "/api/browse-assets") {
    if (checkedLogins > 1) return send({results:[{...work,assetKey:"other",publicId:"other",title:"另一部电影"}]});
    return send({results:[{...work,metadata:{...work.metadata,catalogSection:"extras",accessGroups:[]}}]});
  }
  if (privateSwipeRange && path === "/api/browse-assets") {
    return send({results: url.searchParams.get("channel") === "extras" ? [work] : [], hasMore:false});
  }
  if (path === "/api/browse-assets") {
    const channel = url.searchParams.get("channel");
    if (channel) {
      const view = url.searchParams.get("view");
      const offset = url.searchParams.get("offset");
      const revision = url.searchParams.get("revision");
      if (channel === "movie" && url.searchParams.get("mode") === "random") {
        const seed = url.searchParams.get("seed");
        const previous = randomSeeds.get(cookie) ?? new Set();
        if (view || offset || revision || !seed || previous.has(seed) || url.searchParams.get("limit") !== "24") return send({}, 400);
        previous.add(seed);
        randomSeeds.set(cookie, previous);
        return send({results: [{...work, assetKey: "shuffle-" + previous.size, title: "发现电影 " + previous.size}], hasMore: false});
      }
      if (channel === "movie" && ["doubanRank", "imdbRank", "rottenRank"].includes(view) &&
          url.searchParams.get("mode") === "paged" && offset === "0" && !revision) {
        return send({results: [{ ...work, assetKey: "movie-" + view, title: "榜单 " + view }], hasMore: false});
      }
      if (channel !== "movie" || !["newGood", "topRated"].includes(view) || url.searchParams.get("mode") !== "paged") return send({}, 400);
      const token = "movie-" + view;
      if (browseOnly && view === "topRated" && offset === "0" && !revision && browseCalls.has("more")) {
        console.log("Catalog refresh", ++refreshAttempts);
        if (refreshAttempts === 1) return send({}, 503);
        return send({results:[{...work,assetKey:"refreshed",title:"刷新榜单"}],
          hasMore:true,nextOffset:1,catalogRevision:"refreshed"});
      }
      if (browseOnly && offset === "1" && revision === "refreshed" && view === "topRated") {
        return send({results:[{assetKey:"refreshed",title:"重复项"},{assetKey:"last",title:"更新电影"}],hasMore:false});
      }
      if (offset === "0" && !revision) {
        browseCalls.add(view);
        return send({ results: [{ ...work, assetKey: token, title: view === "newGood" ? "电影精选" : "高分电影" }],
          hasMore: true, nextOffset: 1, catalogRevision: token });
      }
      if (offset === "1" && view === "topRated" && revision === "fresh") {
        browseCalls.add("more");
        return send({ results: [{assetKey:"extra", title:"更多电影"}], hasMore: false });
      }
      if (offset !== "1" || revision !== token) return send({}, 400);
      if (view === "topRated") {
        browseCalls.add("reset");
        return send({ results: [{...work, assetKey: "updated", title: "新版榜单"}], reset: true,
          hasMore: true, nextOffset: 1, catalogRevision: "fresh" });
      }
      return send({results: [{assetKey: "extra",title:"更多电影"}], hasMore: false});
    }
    if (discoverRefresh && url.searchParams.get("mode") === "random") {
      const seed = url.searchParams.get("seed");
      if (!seed || discoverySeeds.has(seed) || url.searchParams.get("limit") !== "24" ||
          ["view","offset","revision"].some(k => url.searchParams.has(k)) || Date.now() < refreshReady) unexpected++;
      discoverySeeds.add(seed);
      const n = discoverySeeds.size;
      if (n === 4) await new Promise(resolve => setTimeout(resolve, 2500));
      if (n === 2) {
        refreshReady = Date.now() + 6000;
        res.setHeader("Retry-After", "6");
        return send({}, 503);
      }
      return send({results:[
        {...work,assetKey:"lucky-" + n,title:"今日推荐 " + n},
        {...work,assetKey:"restricted-bl",title:"受限一",metadata:{accessGroups:["bl"]}},
        {...work,assetKey:"restricted-adult",title:"受限二",metadata:{accessGroups:["adult"]}}
      ],hasMore:true,nextOffset:24});
    }
    if (pullOnly) {
      if (url.searchParams.has("revision") || url.searchParams.get("offset") !== "0") unexpected++;
      const n = refreshAttempts++;
      console.log("Home request", n);
      if (refreshDelay) {
        if (Date.now() < refreshReady) unexpected++;
        if (n === 1) {
          refreshReady = Math.ceil((Date.now() + 10000) / 1000) * 1000;
          res.setHeader("Date", new Date(Date.now() + 3600000).toUTCString());
          res.setHeader("Retry-After", new Date(refreshReady + 3600000).toUTCString());
        }
      }
      if (n === 1) return send({}, 503);
      return send({results:[n ? {...work,assetKey:"pull-"+n} : work],hasMore:false});
    }
    if (searchDelay || pageDelay) browseOffsets.push(url.searchParams.get("offset"));
    if (pageDelay && url.searchParams.get("offset") === "1") {
      if (url.searchParams.get("revision") !== "r1" || Date.now() < pageReady) unexpected++;
      if (!pageReady) {
        pageReady = Date.now() + 16000;
        res.setHeader("Retry-After", "16");
        return send({}, 503);
      }
    }
    if (url.searchParams.get("revision") === "fresh") return send({}, 400);
    if (url.searchParams.get("offset") === "1" && url.searchParams.get("revision") === "r1") {
      if (posterCheck) {
        return send({ results: Array.from({ length: 15 }, (_, i) => ({
          ...work, assetKey: "poster-" + i, title: ["日落之前", "双环星", "极夜之湖", "无海报"][i % 4] + " " + (i + 1),
          metadata: { year: "2026", posters: [{url: "/api/posters/" + ["sunset", "rings", "lake", "missing"][i % 4]}] }
        })), hasMore: false });
      }
      return send({ results: [{assetKey: "second", title: "日落之前"}], hasMore: false });
    }
    if (dockReplacement || dockReplaceRetry) return send({results:[work,alternateMovie],hasMore:false});
    return send({ results: [work], hasMore: true, nextOffset: 1, catalogRevision: "r1" });
  }
  if (path === "/api/search" && castDisclosure) {
    const name = url.searchParams.get("q");
    if (name === "linx") return send({results:[],hasMore:false});
    if (!["林川","Evans, Jr.","lin"].includes(name)) unexpected++;
    return send({results:[{...alternateMovie},
      {...work, assetKey:"restricted", title:"受限作品", metadata:{...work.metadata, accessGroups:["bl"]}}], hasMore:false});
  }
  if (path === "/api/search") {
    if (url.searchParams.has("channel") || url.searchParams.has("view")) return send({}, 400);
    const q = url.searchParams.get("q");
    if (pageDelay) {
      delayedQueries.push(q);
      if (!pageReady || Date.now() >= pageReady) unexpected++;
    }
    if (searchDelay) {
      delayedQueries.push(q);
      if (Date.now() < searchReady) unexpected++;
      if (delayedQueries.length === 1) {
        searchReady = Date.now() + 12000;
        res.setHeader("Retry-After", "12");
        return send({}, 429);
      }
      return send({results:[{...work, assetKey:"hit", title:"重试成功"}]});
    }
    if (searchTabs && ["lake", "river"].includes(q)) {
      return send({results:[{...work, title:"结果 " + q}]});
    }
    if (q === "expired") { sessions.delete(cookie); return send({}, 401); }
    return send({ results: q === "a+b" ? [{ ...work, title: "搜索命中" }] : [] });
  }
  if (detailDelay && path === "/api/library-assets/second") {
    otherDetails++;
    if (!detailReady || Date.now() >= detailReady) unexpected++;
    return send({result: {assetKey:"second", title:"日落之前", summary:"第二部影片可用"}});
  }
  if (detailDelay && path === "/api/library-assets/w_123") {
    if (++detailAttempts === 1) {
      detailReady = Date.now() + 20_000;
      res.setHeader("Retry-After", "20");
      return send({}, 503);
    }
    if (Date.now() < detailReady) unexpected++;
    if (detailAttempts === 2) return send({result:{...work, assetKey:"second", summary:"错误的详情内容"}});
  }
  if (path === "/api/library-assets/w_123") return send({ result: { ...work, summary: "冬夜的湖面", metadata: { ...work.metadata,
    people: ["林一", "林二"], work: { countries: ["中国"], display: { directorLine: "陈三" },
      ratings: [{ label: "IMDb", value: "8.6" }] } } } });
  if (path.startsWith("/api/posters/")) {
    const counts = posterCounts.get(cookie) ?? {};
    counts[path] = (counts[path] ?? 0) + 1;
    posterCounts.set(cookie, counts);
    if ((posterCheck || showcaseCheck || showcaseSessions.has(cookie)) && ["/api/posters/rings", "/api/posters/sunset"].includes(path)) {
      res.writeHead(200, { "Content-Type": "image/jpeg" });
      const name = path.endsWith("rings") ? "scene2" : "scene0";
      return res.end(readFileSync(new URL("WWP/Assets.xcassets/" + name + ".imageset/" + name + ".jpg", import.meta.url)));
    }
  }
  if (path === "/api/posters/lake") {
    calls.add("poster");
    res.writeHead(200, { "Content-Type": "image/jpeg" });
    return res.end(poster);
  }
  send({}, 404);
});

const hlsCheck = process.argv[2] === "--hls-check";
const streamCheck = hlsCheck || process.argv[2] === "--stream-check";
function confirmationFailed() {
  const expected = invalidConfirmations.length + (confirmationTimeout ? 3 : 2);
  const expectedChecks = Array.from({length: expected}, (_, i) => i + 1)
    .flatMap(n => n > expected - 2 ? [n, n] : [n]);
  console.log({loginAttempts, checksByLogin, timeoutClosedMs, loginLogouts, activeSessions: sessions.size, unexpected});
  return loginFailures.length || loginAttempts !== expected || issuedLogins !== expected || loginLogouts !== expected ||
        checksByLogin.join() !== expectedChecks.join() ||
        (confirmationTimeout && !(timeoutClosedMs >= 85000 && timeoutClosedMs <= 105000)) ||
        sessions.size || unexpected;
}

const directCheck = process.argv[2] === "--direct-check";
const catalogOnly = (accessCheck && !appleAccess) || directCheck || (replayCheck && !replayOnly) || (lostGrant && !interruptedOnly) || (resumeCheck && !resumeOnly) || specsCheck || showcaseCheck || browseCheck || stepsCheck || posterCheck || shelfCheck || process.argv[2] === "--catalog-only" || streamCheck;
server.listen(catalogOnly ? 18567 : 0, "127.0.0.1", () => {
  const port = String(server.address().port);
  origin = "http://127.0.0.1:" + port;
  if (catalogOnly) {
    console.log("Catalog fixture ready on loopback");
    for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => {
      console.log({ activeSessions: sessions.size, opened, released, cancelled, heartbeats, outstanding: seats.size,
        segments: [...calls].filter(k => k.endsWith(".m4s")).length,
        range: calls.has("range"), poster: calls.has("poster"), logout: calls.has("logout") });
      if (androidDevices || macDevices) {
        console.log({challenges, replaced, deviceReads, deviceDeletes, unexpected, active: sessions.size});
        process.exitCode = !replaced || !installation || deviceReads < 2 || deviceDeletes !== 1 || unexpected || sessions.size ? 1 : 0;
        server.close();
        return;
      }
      if (savedLoginCheck) {
        console.log({issuedLogins, checkedLogins, loginLogouts, unexpected, active:sessions.size});
        process.exitCode = issuedLogins !== 2 || checkedLogins !== (windowsRestore ? 6 : 4) || loginLogouts !== 2 || unexpected || sessions.size ? 1 : 0;
        server.close();
        return;
      }
      console.log({ posterRequests: [...posterCounts.values()] });
      if (blCheck) {
        console.log({calls:[...calls], requestedEpisodes, unexpected, active:sessions.size});
        const sequence = process.env.WWP_BL_AUTO === "1" ? mobileShortKeys.join() :
          process.env.WWP_BL_REPLAY === "1" ? "demo/episode,demo/first,demo/episode,demo/episode,demo/end,demo/episode,demo/episode" :
          process.env.WWP_BL_DETAIL === "1" ? "demo/episode,demo/first,demo/episode,demo/episode,demo/end,demo/episode" :
          process.env.WWP_BL_NEXT === "1" ? "demo/episode,demo/first,demo/episode,demo/episode,demo/end" :
          process.env.WWP_BL_RESUME === "1" ? "demo/episode,demo/first,demo/episode,demo/episode" :
          switchShorts ? "demo/episode,demo/first,demo/episode" : "demo/episode";
        process.exitCode = unexpected || sessions.size || requestedEpisodes.join() !== sequence ||
          !["range","logout","short-list","short-search","plain-list","mixed-home","mixed-search","mixed-shorts"].every(key => calls.has(key)) ? 1 : 0;
        server.close();
        return;
      }
      if (slowGrant) {
        console.log({grantAttempts, abortedGrants, issued: directPaths.size, unexpected, active: sessions.size});
        process.exitCode = grantAttempts !== 2 || abortedGrants !== 1 || directPaths.size !== 1 ||
          unexpected || sessions.size || redirectFailures() || !calls.has("range") || !calls.has("logout") ? 1 : 0;
        server.close();
        return;
      }
      if (confirmationTransport) {
        process.exitCode = confirmationFailed() ? 1 : 0;
        server.close();
        return;
      }
      if (loginRecovery) {
        console.log({loginAttempts, loginAborts, unexpected});
        process.exitCode = loginAttempts !== finalLogin || loginAborts !== Number(cancelLogin) ||
          sessions.size || !calls.has("logout") || unexpected ? 1 : 0;
        server.close();
        return;
      }
      if (clientLogout) {
        console.log({logoutAttempts, overlap, pendingLogout, sessions:sessions.size, grants:directPaths.size});
        process.exitCode = logoutAttempts !== 2 || !overlap || pendingLogout || sessions.size ||
          directPaths.size !== 1 || unexpected || redirectFailures() || !calls.has("range") ? 1 : 0;
        server.close();
        return;
      }
      if (accessCheck) {
        process.exitCode = accessFailed() ? 1 : 0;
        server.close();
        return;
      }
      if (directCheck && autoCheck) {
        const counts = [...synced.values()];
        console.log({syncedEntryCounts: counts});
        const finishedNext = process.env.TEST_RUNNER_WWP_AUTO_NEXT === "1";
        const skipped = process.env.TEST_RUNNER_WWP_SKIP_NEXT === "1";
        const expectedCounts = skipped ? "2,2,1" : nextResume ? (finishedNext ? "2,1,0" : "2,1,1") : "1,0";
        if (counts.length !== 1 || counts[0].join() !== expectedCounts) {
          process.exitCode = 1;
          server.close();
          return;
        }
      }
      if (directCheck) {
        if (androidUHD && (requestedEpisodes.join() !== expectedSeries.join() || expectedSeries.some(key => !readEpisodes.has(key)))) unexpected++;
        if (grantHold) {
          console.log({grantAttempts, afterDeadlineMs:waitMs});
          if (grantAttempts !== 3 || waitMs < 0) unexpected++;
        }
        if (androidGrantDisconnect) {
          console.log({grantAttempts, waitMs});
          if (grantAttempts !== (androidRepeatDisconnect ? 4 : 3) || !(waitMs >= 1000 && waitMs < 6000)) unexpected++;
        }
        console.log({direct: directPaths.size, requestedEpisodes, redirected: redirected.size, unexpected, rejectedRanges});
        if (seekHang) console.log({blockedCount, pendingMedia});
        process.exitCode = (androidBuffer && !resumedBytes) || (retryPlayer && !failedRenewal) || redirectFailures() || (nextPlayback ? nextFailed() : directPaths.size !== initialRequests) || ((renew || stalledJump) && (seekHang ? !blockedCount || pendingMedia : !rejectedRanges)) || unexpected || sessions.size || !calls.has("logout") || !calls.has("range") ? 1 : 0;
        server.close();
        return;
      }
      if (replayCheck) {
        process.exitCode = replayPassed() ? 0 : 1;
        server.close();
        return;
      }
      if (lostGrant) {
        console.log({ usageReads, mediaRequests });
        process.exitCode = (usageCheck && usageReads !== 4) || sessions.size || seats.size || opened !== 1 || released !== 1 ||
          cancelled || heartbeats || mediaRequests || !calls.has("logout") ? 1 : 0;
        server.close();
        return;
      }
      if (specsCheck && (!calls.has("specs") || calls.has("unexpected-admission"))) {
        process.exitCode = 1;
        server.close();
        return;
      }
      if (showcaseCheck && !calls.has("showcase-detail")) {
        process.exitCode = 1;
        server.close();
        return;
      }
      if (browseCheck) {
        console.log({browseCalls: [...browseCalls]});
        if (browseCalls.size !== 4) { process.exitCode = 1; server.close(); return; }
      }
      if (stepsCheck || reviewNext) {
        console.log({ nextPreviews, nextAdmissions });
        if (nextFailed() || unexpected || nextAdmissions || released) {
          process.exitCode = 1;
          server.close();
          return;
        }
      }
      if (posterCheck && ![...posterCounts.values()].some(counts =>
          ["lake", "rings", "sunset"].every(name => counts["/api/posters/" + name] === 1) && counts["/api/posters/missing"] >= 1)) {
        process.exitCode = 1;
        server.close();
        return;
      }
      if (shelfCheck) {
        const changed = [...shelves.values()].filter(s => s.revision !== "0");
        console.log({ conflicts, revisions: changed.map(s => s.revision) });
        if (changed.length !== 1 || changed[0].revision !== "4" || changed[0].entries.length || conflicts !== 1) {
          process.exitCode = 1;
          server.close();
          return;
        }
      }
      if (resumeCheck) {
        console.log({resumeReads, resumeWrites, movedProgress, nextPreviews, nextAdmissions});
        if (!movedProgress || resumeReads < 3 || resumeWrites || unexpected || directPaths.size !== 1 || !calls.has("range") || expected < 2) {
          process.exitCode = 1;
          server.close();
          return;
        }
      } else if (syncCheck) {
        console.log({ syncedEntryCounts: [...synced.values()], interruptedUpload });
        if ((retryCheck && !interruptedUpload) || synced.size !== 1 || [...synced.values()][0].join() !== (autoCheck ? "1,0" : "1")) {
          process.exitCode = 1;
          server.close();
          return;
        }
      }
      const plays = process.env.TEST_RUNNER_WWP_CAPTION_MEMORY === "1" ? 3 : 2;
      const invalid = streamCheck
        ? opened !== plays || released !== plays + 2 || cancelled !== 1 || !heartbeats ||
          (hlsCheck ? !calls.has("init.mp4") || !calls.has("segment-00000.m4s") || !calls.has("segment-00004.m4s") : !calls.has("range"))
        : opened !== 0;
      process.exitCode = sessions.size || seats.size || invalid || !calls.has("logout") ? 1 : 0;
      server.close();
    });
    return;
  }
  const macArgs = macIdle ? ["--idle-replay"] : macInterrupted ? ["--interrupted-ui"] : [];
  if (macStream && process.argv.includes("--repeat-file")) macArgs.push("--repeat-file");
  if (macStream && grantHold) macArgs.push("--hold");
  if (macConfirmation) macArgs.push("--confirmation-transport");
  if (macKeepLogin) macArgs.push("--keep-login");
  if (macDeviceUI) macArgs.push("-emailOnlyFixture");
  if (macScopes) macArgs.push("--search-scopes", "-emailOnlyFixture");
  if (macShortMigration) macArgs.push("--short-migration");
  if (macPrivateExit) macArgs.push("--exit-private");
  if (macShortAutoplay) macArgs.push("--short-autoplay");
  if (macStream && stalledJump) macArgs.push("--stalled-jump");
  if (macStream && slowGrant) macArgs.push("--slow-grant");
  if (macBuffer) macArgs.push("--buffer");
  if (macStream && appleAccess) macArgs.push("--access");
  if (macStream && reviewNext) macArgs.push("--review-next");
  if (macInterrupted && process.argv.includes("--resume")) macArgs.push("--resume");
  const runIOS = (args, role = "") => spawn("xcodebuild", ["-project", "WWP.xcodeproj", "-scheme", tvDevices ? "WWPTV" : "WWP",
    "-derivedDataPath", "../../.local-data/apple/build", "-parallel-testing-enabled", "NO", "-collect-test-diagnostics", "never",
    "COMPILER_INDEX_STORE_ENABLE=NO", ...args, "test"], {
    cwd: here, stdio: "inherit", env: { ...process.env, TEST_RUNNER_WWP_SWIPE_ROLE: role, TEST_RUNNER_WWP_FIXTURE_PORT: port, TEST_RUNNER_WWP_EXPIRE_ONLY: expireOnly ? "1" : "0", TEST_RUNNER_WWP_REPLAY: idleReplay ? "idle" : replayOnly ? "1" : "0", TEST_RUNNER_WWP_INTERRUPTED: interruptedOnly ? "1" : "0", TEST_RUNNER_WWP_EMBEDDED_ONLY: embeddedOnly ? "1" : "0" }
  });
  let pairedStage = 0;
  const macRunner = macDeviceUI ? "../../.local-data/apple/MacDeviceUIChecks"
    : macStream ? (process.env.WWP_MAC_STREAM_RUNNER || "../../.local-data/apple/MacStreamChecks")
    : (process.env.WWP_MAC_CHECKS_RUNNER || "../../.local-data/apple/MacChecks");
  let runner = mac ? spawn(macRunner, macArgs, {
    cwd: here, stdio: embeddedCheck ? ["pipe", "inherit", "inherit"] : "inherit", env: { ...process.env, WWP_FIXTURE_PORT: port }
  }) : runIOS(process.argv.slice(2), pairedSeries || pairedTest ? "send" : "");
  if (mac && embeddedCheck) {
    runner.stdin.on("error", error => { if (error.code !== "EPIPE") console.error(error.message); });
    runner.stdin.end(video);
  }
  for (const signal of ["SIGINT", "SIGTERM"]) process.once(signal, () => runner.kill(signal));
  runner.on("error", () => { server.close(); process.exitCode = 1; });
  runner.on("close", function finish(code) {
    if (pairedSeries && !seriesReceiving && code === 0 && !unexpected && !sessions.size &&
        seriesSeconds >= 12 && seriesSeconds < 20) {
      seriesReceiving = true;
      runner = runIOS(["-destination", "platform=iOS Simulator,id=" + secondDevice,
        freshSeries ? "-only-testing:WWPUITests/OnlineTests/testFreshSeries" : "-only-testing:WWPUITests/OnlineTests/testPairedSeries"], String(Math.floor(seriesSeconds)));
      runner.once("error", () => { server.close(); process.exitCode = 1; });
      runner.once("close", finish);
      return;
    }
    if (pairedTest && code === 0 && pairedStage < 2 && swipeWrites.length > pairedStage) {
      pairedStage++;
      runner = pairedStage === 1
        ? runIOS(["-destination", "platform=iOS Simulator,id=" + secondDevice,
            pairedHistory ? "-only-testing:WWPUITests/OnlineTests/testPairedHistory"
              : "-only-testing:WWPUITests/OnlineTests/testPairedSwipe"], "receive")
        : runIOS(process.argv.slice(2), "verify");
      runner.once("error", () => { server.close(); process.exitCode = 1; });
      runner.once("close", finish);
      return;
    }
    server.close();
    if (deviceTest) {
      console.log({challenges, replaced, deviceReads, deviceDeletes, unexpected, active: sessions.size});
      process.exitCode = !replaced || !installation || deviceReads !== 2 || deviceDeletes !== 1 || unexpected || sessions.size ? 1 : (code ?? 1);
      return;
    }
    if (pairedHistory) {
      console.log({historyWrites, pairedStage, issuedLogins, checkedLogins});
      if (!calls.has("restored-scope") || issuedLogins !== 3 || checkedLogins !== 4) unexpected++;
      if (pairedStage !== 2 || historyWrites[0]?.join() !== "demo/part-97" ||
          historyWrites.slice(1).some(ids => ids.join() !== "demo/part-96,demo/part-97")) unexpected++;
    } else if (pairedTest) {
      console.log({swipeWrites, pairedStage});
      if (pairedStage !== 2 || !(swipeWrites[0]?.[0] >= 8) ||
          swipeWrites.slice(1).some(entries => entries.some(seconds => seconds > 5))) unexpected++;
    }
    if (stopRefresh) {
      console.log({refreshAttempts, cancelledShorts, unexpected, active:sessions.size});
      process.exitCode = refreshAttempts !== 3 || cancelledShorts !== 2 || unexpected || sessions.size ||
        !calls.has("mixed-home") || !calls.has("mixed-shorts") || !calls.has("short-list") ||
        !calls.has("logout") || requestedEpisodes.length ? 1 : (code ?? 1);
      return;
    }
    if (slowShortCatalog) {
      console.log({shortRequests, cancelledShorts, unexpected, active:sessions.size});
      process.exitCode = shortRequests !== 3 || cancelledShorts !== 1 || unexpected || sessions.size ||
        !calls.has("short-list") || !calls.has("logout") || requestedEpisodes.length ? 1 : (code ?? 1);
      return;
    }
    if (restrictedConflict) {
      console.log({issuedLogins, checkedLogins, requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = issuedLogins !== 1 || checkedLogins !== 2 || !seeded.size ||
        requestedEpisodes.join() !== "demo/first" || unexpected || sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (uploadShort) {
      console.log({marker:calls.has("stored-marker"), requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = !calls.has("stored-marker") || requestedEpisodes.join() !== "demo/first" ||
        unexpected || sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (remoteFilter) {
      console.log({seeded:seeded.size, grants:requestedEpisodes.length, unexpected, active:sessions.size});
      process.exitCode = !seeded.size || requestedEpisodes.length || unexpected || sessions.size ||
        !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (syncedChapter) {
      console.log({detailAttempts, introAdvanced, checkedLogins, grants:requestedEpisodes.length, unexpected, active:sessions.size});
      process.exitCode = (restartIntro && (checkedLogins !== 2 || issuedLogins !== 1)) || (syncedIntro && !introAdvanced) || detailAttempts !== 1 || !seeded.size || requestedEpisodes.length || unexpected ||
        sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (longShortPicker) {
      if (finalShort) {
        console.log({issuedLogins, checkedLogins});
        if (issuedLogins !== (clearFinished ? 1 : 2) || checkedLogins !== 3) unexpected++;
      }
      if (restartShort || reopenTruncated || reopenMerged) {
        console.log({issuedLogins, checkedLogins});
        if (issuedLogins !== 1 || checkedLogins !== 2) unexpected++;
      }
      if (chapterRetry) {
        const [first, failed, retry] = nativePlaybackGrants;
        if (nativePlaybackGrants.length !== (repeatedDisconnect ? 4 : 3) || (repeatedDisconnect && nativePlaybackGrants[3].id !== failed.id) || first.id === failed.id || (chapterRateLimit ? failed.id === retry.id : failed.id !== retry.id) ||
            nativePlaybackGrants.map(g => g.attempt).join() !== (chapterRateLimit ? "1,1,1" : repeatedDisconnect ? "1,1,2,3" : "1,1,2")) unexpected++;
      }
      if (mixedProgress) {
        console.log({conflictReads, conflictWrites, mixedResult});
        const local = mixedResult?.["demo/part-96"];
        if (conflictReads !== (changedAfterAck ? 7 : retryChoices ? 6 : 5) || !calls.has("short-search") || conflictWrites !== (retryChoices && !lostProgressAck ? 2 : 1) || !(local >= 1 && local < 15) ||
            mixedResult?.["demo/part-97"] !== (changedAfterAck ? 21 : 19) || Object.keys(mixedResult).length !== 2) unexpected++;
      }
      if (siteAdoptionRetry) {
        console.log({detailAttempts});
        if (detailAttempts !== (revokeAdoption ? 2 : 5)) unexpected++;
      }
      if (compareProgress) {
        console.log({conflictReads, conflictWrites, finalProgress, cancelledProgressReads});
        if (siteProgressHold) {
          console.log({progressAttempts});
          if (progressAttempts !== 6) unexpected++;
        }
        if (cancelSiteAdoption && cancelledProgressReads !== 1) unexpected++;
        if (revokeAdoption) {
          if (!calls.has("adoption-revoked") || conflictReads !== 1 || conflictWrites !== 0) unexpected++;
        } else if (conflictReads !== 4 || conflictWrites !== (keepLocal ? 1 : 0) ||
            (keepLocal ? !(finalProgress >= 1 && finalProgress < 11.5) : finalProgress !== 19)) unexpected++;
      }
      if (quickDelay) {
        console.log({detailAttempts, quickReady: !!quickReady});
        if (!quickReady || detailAttempts !== 3) unexpected++;
      }
      if (resumeAccess) {
        console.log({detailAttempts, cancelledDetails});
        if (detailAttempts !== 6 || cancelledDetails !== 2) unexpected++;
      }
      if (audioTimeout) {
        console.log({blockedCount, pendingMedia, waitMs});
        if (!blockedCount || pendingMedia || !(waitMs >= 12500 && waitMs < 20000)) unexpected++;
      }
      if (chapterStopRetry) {
        const [first, retry] = nativePlaybackGrants;
        const sameSession = nativePlaybackGrants.length === 2 && validPlaybackSession(first.id) &&
          first.id === retry.id && first.attempt === 1 && retry.attempt === 2;
        if (!sameSession) unexpected++;
        console.log({sameSession, attempts: nativePlaybackGrants.map(grant => grant.attempt)});
      }
      console.log({ calls:[...calls], requestedEpisodes, unexpected, active:sessions.size });
      process.exitCode = unexpected || sessions.size || requestedEpisodes.join() !== longShortKeys.join() ||
        !["range","logout","short-list"].every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (macScopes) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      const required = ["mixed-search","library-only-search","mixed-short-search","no-short-match","logout"];
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== (macKeepLogin ? 3 : 1) ||
        requestedEpisodes.length || !required.every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (macShortMigration) {
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size, grants:requestedEpisodes.length});
      process.exitCode = issuedLogins !== 4 || checkedLogins !== 4 || unexpected || sessions.size ||
        requestedEpisodes.length || !calls.has("short-list") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (macPrivateExit) {
      const valid = slowGrant
        ? grantAttempts === 1 && abortedGrants === 1 && !requestedEpisodes.length && !calls.has("range")
        : requestedEpisodes.join() === "demo/first" && calls.has("range");
      console.log({valid,grantAttempts,abortedGrants,requestedEpisodes,unexpected,active:sessions.size});
      process.exitCode = !valid || unexpected || sessions.size || !calls.has("short-list") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (macShortAutoplay) {
      console.log({ calls:[...calls], requestedEpisodes, unexpected, active:sessions.size });
      process.exitCode = unexpected || sessions.size || requestedEpisodes.join() !== macShortKeys.join() ||
        !["range","logout","short-list"].every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (delayedSite) {
      console.log({resumeReads,calls:[...calls],unexpected,active:sessions.size});
      process.exitCode = unexpected || (backgroundCheck && !calls.has("background-cancel")) || (switchDuringCheck && !calls.has("switch-pending")) || resumeReads !== 3 || !calls.has("rechecked-private") || !calls.has("rechecked-public") || requestedEpisodes.length || sessions.size || !calls.has("late-catalog") ||
        !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (pendingShort) {
      console.log({requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || requestedEpisodes.join() !== "demo/episode" ||
        !calls.has("range") || !calls.has("logout") || !calls.has("short-list") ? 1 : (code ?? 1);
      return;
    }
    if (syncCycle) {
      console.log({cycleRequests, cycleSavedCount, issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins < 2 ||
        cycleSavedCount !== 0 || cycleRequests.join() !== "GET,GET,GET,GET,POST,GET" || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (recentLayout) {
      console.log({calls:[...calls], unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || requestedEpisodes.length ||
        !["mixed-search","mixed-short-search","logout"].every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (mixedChannels) {
      console.log({ calls:[...calls], requestedEpisodes, unexpected, active:sessions.size });
      const required = ["no-short-match","library-only-search","original-movie-search","restored-movie-search","lost-shorts","mixed-home","mixed-search","mixed-shorts","mixed-short-search","range","logout","plain-list","plain-search"];
      if (scopeOnlyChange) required.push("history-before","history-after");
      process.exitCode = unexpected || sessions.size || requestedEpisodes.join() !== "demo/first" ||
        !required.every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (zoneShelf) {
      console.log({privateDetailStarts,privateDetailCancellations,zoneShelfReads,shelfOffsets,issuedLogins,checkedLogins,unexpected,active:sessions.size});
      process.exitCode = (zoneShelfDetail && (privateDetailStarts !== 1 || privateDetailCancellations !== 1)) ||
        shelfOffsets.join() !== "0,1,2,3,4,5,6,7,8,9" || zoneShelfReads !== 4 || unexpected || sessions.size || issuedLogins !== 1 ||
        checkedLogins !== 1 || requestedEpisodes.length || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (pinUpgrade) {
      console.log({calls:[...calls], requestedEpisodes, issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== (existingPin ? 1 : inlineSetup ? 3 : 2) ||
        (hiddenUpgrade && !calls.has("hidden-detail")) || checkedLogins !== (existingPin ? pinRestoreChecks : inlineSetup ? 4 : 3) || (inlineSetup && !calls.has("wrong-password")) ||
        requestedEpisodes.join() !== "demo/first,demo/first" ||
        !["short-list","range","logout"].every(k => calls.has(k)) ? 1 : (code ?? 1);
      return;
    }
    if (cancelPinRecovery) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, checkAborts, loginLogouts, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 3 || checkedLogins !== 3 ||
        checkAborts !== 1 || loginLogouts !== 2 || calls.has("/api/auth/login") || requestedEpisodes.length ||
        !calls.has("short-list") || !calls.has("late-verification-logout") ? 1 : (code ?? 1);
      return;
    }
    if (pinExpiry) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 4 || checkedLogins !== 4 || calls.has("/api/auth/login") ||
        requestedEpisodes.length || !["short-list","logout"].every(k => calls.has(k)) ? 1 : (code ?? 1);
      return;
    }
    if (pinRecovery) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 4 || checkedLogins !== 5 || calls.has("/api/auth/login") ||
        requestedEpisodes.length || !["pin-account-mismatch","short-list","wrong-password","recovery-wait","recovery-retry","logout"].every(k => calls.has(k))
        ? 1 : (code ?? 1);
      return;
    }
    if (pinCooldown) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 2 || checkedLogins !== 3 ||
        requestedEpisodes.length || !["mixed-home","adult-member","adult-list","logout"].every(k => calls.has(k))
        ? 1 : (code ?? 1);
      return;
    }
    if (pinLandscape || setupWithoutUnlock) {
      const expectedSessions = pinLandscape ? 2 : 1;
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== expectedSessions || checkedLogins !== expectedSessions ||
        (pinLandscape && calls.has("/api/auth/login")) ||
        requestedEpisodes.length || calls.has("short-list") === setupWithoutUnlock || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (privateRecovery) {
      const [first, retry, fresh] = nativePlaybackGrants;
      const separate = nativePlaybackGrants.length === 3 && validPlaybackSession(first.id) &&
        first.attempt === 1 && retry.attempt === 2 && retry.id === first.id &&
        validPlaybackSession(fresh.id) && fresh.attempt === 1 && fresh.id !== first.id;
      console.log({separate, requestedEpisodes, issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = !separate || unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 1 ||
        requestedEpisodes.join() !== "demo/first,demo/first" || !calls.has("range") ||
        !calls.has("short-list") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (privateMedia) {
      console.log({blockedCount, pendingMedia, requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 1 ||
        requestedEpisodes.join() !== "demo/first" || !blockedCount || pendingMedia ||
        !calls.has("short-list") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (privateGrant) {
      console.log({grantAttempts, abortedGrants, calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 1 ||
        grantAttempts !== (privateFailure ? 2 : 1) || abortedGrants !== (privateFailure ? 0 : 1) || requestedEpisodes.length || calls.has("range") ||
        !calls.has("short-list") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (privateSearchSwitcher) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || !calls.has("private-search") ||
        !calls.has("private-only-public-search") || !calls.has("private-credit") ||
        !calls.has("logout") || calls.has("range") || requestedEpisodes.length ? 1 : (code ?? 1);
      return;
    }
    if (pinCheck) {
      console.log({calls:[...calls], issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 2 ||
        (zoneCheck && (!calls.has("private-lookup") || !calls.has("private-search") || !calls.has("private-no-match"))) || !calls.has("short-list") || !calls.has("logout") || !calls.has("range") ||
        requestedEpisodes.join() !== "demo/first" ? 1 : (code ?? 1);
      return;
    }
    if (blCheck) {
      console.log({ calls:[...calls], requestedEpisodes, issuedLogins, checkedLogins, unexpected, active:sessions.size });
      process.exitCode = (blRestart && (!calls.has("cinema-only") || issuedLogins !== 2 || checkedLogins !== 6)) ||
        unexpected || sessions.size || requestedEpisodes.join() !== mobileShortKeys.join() ||
        !["range","logout","short-list","short-search"].every(key => calls.has(key)) ? 1 : (code ?? 1);
      return;
    }
    if (confirmationTransport) {
      process.exitCode = confirmationFailed() ? 1 : (code ?? 1);
      return;
    }
    if (passcodeConfirmation) {
      console.log({loginAttempts, confirmationChecks, checksByLogin, loginLogouts, activeSessions: sessions.size, unexpected});
      process.exitCode = loginAttempts !== 5 || checksByLogin.join() !== "2,2,3,4,5,5" || loginLogouts !== 4 ||
        sessions.size || unexpected ? 1 : (code ?? 1);
      return;
    }
    if (loginRecovery) {
      if (loginTimeout && !(timeoutClosedMs >= 85000 && timeoutClosedMs <= 105000)) unexpected++;
      if (cancelCheck && credentialSubmissions !== finalLogin + 1 + Number(loginTimeout)) unexpected++;
      console.log({credentialSubmissions, loginAttempts, loginAborts, checkAborts, checksByLogin, loginLogouts, activeSessions: sessions.size, unexpected});
      process.exitCode = loginAttempts !== finalLogin || loginAborts !== Number(cancelLogin) ||
        checkAborts !== Number(cancelCheck) || (cancelCheck && checksByLogin.join() !== "6,6,7,7") ||
        loginLogouts !== 1 + Number(cancelCheck) ||
        sessions.size || !calls.has("logout") || unexpected ? 1 : (code ?? 1);
      return;
    }
    if (process.argv.includes("-only-testing:WWPUITests/OnlineTests/testLargeSwipeHelp")) {
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins || checkedLogins || requestedEpisodes.length ? 1 : (code ?? 1);
      return;
    }
    if (singleEmailLogin) {
      const invalidPlayback = castDisclosure
        ? requestedEpisodes.join() !== "demo/next" || !readEpisodes.has("demo/next") || readEpisodes.has("demo/episode")
        : requestedEpisodes.length !== 0;
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size, requestedEpisodes, read:[...readEpisodes]});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 1 ||
        !calls.has("logout") || invalidPlayback ? 1 : (code ?? 1);
      return;
    }
    if (landscapeRelogin) {
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 2 || checkedLogins !== 2 ||
        !calls.has("wide-cancel") || !calls.has("wide-limit") || !calls.has("logout") || requestedEpisodes.length ? 1 : (code ?? 1);
      return;
    }
    if (delayedLogout) {
      console.log({logoutAttempts, overlap, pendingLogout, sessions: sessions.size, grants:directPaths.size});
      process.exitCode = logoutAttempts !== 2 || !overlap || pendingLogout || sessions.size ||
        directPaths.size !== 1 || unexpected || !calls.has("range") ? 1 : (code ?? 1);
      return;
    }
    if (appleAccess) {
      process.exitCode = accessFailed() ? 1 : (code ?? 1);
      return;
    }
    if (replayOnly) {
      process.exitCode = replayPassed() ? (code ?? 1) : 1;
      return;
    }
    if (interruptedOnly) {
      console.log({expected, opened, released, activeSessions: sessions.size, outstanding: seats.size,
        heartbeats, mediaRequests, nextAdmissions, usageReads});
      process.exitCode = usageReads !== (macInterrupted ? 3 : 4) || expected !== 1 || opened !== 1 || released !== 1 || cancelled || sessions.size ||
        seats.size || heartbeats || nextAdmissions || mediaRequests || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (refreshCheck && accessReads !== 4) {
      console.error("Unexpected permission check count", accessReads);
      process.exitCode = 1;
      return;
    }
    if (macStream && syncCheck) {
      console.log({syncedEntryCounts: synced.get(pairedMember)});
      if (synced.get(pairedMember)?.join() !== "1,0") {
        process.exitCode = 1;
        return;
      }
    }
    if (!macStream && (directCatalog || hourCheck) && syncCheck &&
        (synced.size !== expected || [...synced.values()].some(items => !items.includes(1) || items.at(-1) !== 0))) {
      console.error("Missing synchronized progress or completion");
      process.exitCode = 1;
      return;
    }
    if (syncedRemoval) {
      if (retryRecentSync && !calls.has("recent-sync-unavailable")) unexpected++;
      console.log({conflictReads, conflictWrites, remainingAfterRemoval, retryRecentSync, issuedLogins, checkedLogins, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 1 || checkedLogins !== 4 ||
        conflictReads !== 5 || conflictWrites !== (keepRemoteRemoval ? 0 : 1) || remainingAfterRemoval !== (keepRemoteRemoval ? 1 : 0) || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (removalCheck) {
      console.log({issuedLogins, checkedLogins, requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = unexpected || sessions.size || issuedLogins !== 3 || checkedLogins !== 5 ||
        requestedEpisodes.join() !== "demo/episode,demo/episode" || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (persistentLogin) {
      if ((durableEmail || emailPlaybackUpgrade) && calls.has("/api/auth/login")) unexpected++;
      if ((durableEmail || emailPlaybackUpgrade || emailUpgrade || renewLogin || restoreDraft || restoreExpiry || restoreCooldown) && !calls.has("/api/auth/email-login")) unexpected++;
      if (passcodeUpgrade && (!calls.has("/api/auth/login") || !calls.has("/api/auth/email-login"))) unexpected++;
      console.log({issuedLogins, checkedLogins, unexpected, active:sessions.size});
      if (cancelRestore || restoreDraft) console.log({restoreAborts});
      if (upgradeResume) console.log({requestedEpisodes});
      const rewindReplay = upgradeResume && process.env.TEST_RUNNER_WWP_REPLAY_REWIND === "1";
      const upgradePlays = rewindReplay ? 4 : process.env.TEST_RUNNER_WWP_UPGRADE_SWIPE === "1" ? 3 : 2;
      process.exitCode = (offPage && ![1,2,3].every(n => calls.has("details-" + n))) || (cadence && (requestedEpisodes.join() !== "demo/episode" || !calls.has("range"))) ||
        (upgradeResume && (requestedEpisodes.join() !== Array(upgradePlays).fill("demo/episode").join() || !calls.has("range"))) ||
        unexpected || sessions.size || issuedLogins !== (passcodeUpgrade || emailIdentityChange || expiredEmailRelogin ? 2 : 1) || checkedLogins !== (rewindReplay ? (upgradeUnavailable ? 5 : 4) : emailIdentityChange ? 3 : passcodeUpgrade ? 4 : expiredEmailRelogin ? 2 : localLoginExpiry ? 1 : restoreDraft ? 6 : restoreExpiry ? 17 : upgradeUnavailable || restoreCooldown ? 4 : (cancelRestore || renewLogin || upgradeResume) ? 3 : 2) ||
        ((!localLoginExpiry || expiredEmailRelogin) && !restoreExpiry && !calls.has("logout")) ? 1 : (code ?? 1);
      return;
    }
    if (tapEnd) {
      if (cancelDockAuto) {
        console.log({grantAttempts, abortedGrants});
        if (grantAttempts !== (cancelHistoryAuto ? 1 : 2) || abortedGrants !== 1) unexpected++;
      }
      if (boundaryResume && (issuedLogins !== 1 || checkedLogins !== 2 || !readEpisodes.has("demo/episode"))) unexpected++;
      console.log({requestedEpisodes, read: [...readEpisodes], unexpected, active: sessions.size});
      const failed = cancelHistoryAuto ? requestedEpisodes.join() !== "demo/episode" || readEpisodes.has("demo/next")
        : (crossMissing || (truncatedAuto && !dismissDockGap)) ? requestedEpisodes.join() !== expectedSeries.join() || !readEpisodes.has("demo/next")
        : singleMergedPicker ? requestedEpisodes.join() !== expectedSeries.join()
        : movieFailure ? requestedEpisodes.join() !== expectedSeries.join() || !readEpisodes.has("demo/episode") || !readEpisodes.has("demo/next") || readEpisodes.has("demo/director")
        : qualityFailure ? requestedEpisodes.join() !== expectedSeries.join() || !readEpisodes.has("demo/episode") || readEpisodes.has("demo/high-1")
        : (uhdSeries || movieVersions) ? requestedEpisodes.join() !== expectedSeries.join() || expectedSeries.some(key => !readEpisodes.has(key))
        : expectedSeries ? requestedEpisodes.join() !== expectedSeries.join() || !readEpisodes.has("demo/next")
        : nextFailed() || requestedEpisodes[0] !== "demo/episode";
      process.exitCode = failed || (movieVersions && !movieFailure && (issuedLogins !== 1 || checkedLogins !== 2)) || (!uhdSeries && (pairedSeries ? !seriesReceiving || issuedLogins !== 2 : mergedSite ? mergedReads !== 4 : !readEpisodes.has("demo/episode"))) ||
        unexpected || sessions.size || !calls.has("logout") || !calls.has("range") ? 1 : (code ?? 1);
      return;
    }
    if (longSwipe) {
      if (segmentedRate) {
        console.log({segmentedParts:[...segmentedParts]});
        if (!segmentedParts.has("index.m3u8") || !segmentedParts.has("init.mp4") ||
            ![...segmentedParts].some(part => part.endsWith(".m4s"))) unexpected++;
      }
      console.log({requestedEpisodes, unexpected, active:sessions.size});
      if (movieRelaunch) console.log({issuedLogins, checkedLogins});
      process.exitCode = (movieRelaunch && (issuedLogins !== 1 || checkedLogins !== 2)) ||
        unexpected || sessions.size || (largeSecond && !readEpisodes.has("demo/next")) ||
        requestedEpisodes.join() !== (largeSecond ? "demo/next" : dockReplacement ? "demo/episode,demo/next" : Array(reopenRate ? 3 : replaySample ? 2 : nativeScrubber ? 1 : 4).fill("demo/episode").join()) ||
        !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (stalledJump) {
      const playbackId = nativePlaybackGrants[0]?.id;
      const events = nativePlaybackDiagnostics.map(({attempt, event}) => [attempt, event].join(":"));
      const secondId = nativePlaybackGrants[1]?.id;
      const observed = (id, name) => nativePlaybackDiagnostics.some(event =>
        event.playbackSessionId === id && event.event === name);
      if (blockedResume) {
        const count = exitResumeRange ? 2 : 3;
        const resumed = nativePlaybackDiagnostics.filter(e => e.playbackSessionId === secondId);
        const passed = validPlaybackSession(playbackId) && validPlaybackSession(secondId) && playbackId !== secondId &&
          nativePlaybackGrants.length === count && nativePlaybackGrants.every((g,i) =>
            g.id === (i ? secondId : playbackId) && g.attempt === (i || 1)) &&
          calls.has("second-range") && observed(playbackId, "stalled") &&
          resumed.some(e => e.event === "loadstart" && e.attempt === 1 && e.currentTime === 3610) &&
          !resumed.some(e => e.attempt === 1 && ["playing","recovered"].includes(e.event)) &&
          (exitResumeRange ? resumed.every(e => !["error","retry"].includes(e.event)) :
            resumed.some(e => e.event === "error" && e.attempt === 1 && e.failureReason === "seekTimeout") &&
            resumed.some(e => e.event === "retry" && e.retryKind === "automatic" && e.currentTime === 3610) &&
            resumed.some(e => e.event === "recovered" && e.attempt === 2 && e.currentTime >= 3610 && e.currentTime < 3618));
        console.log({events, passed, pendingMedia, unexpected, grants:directPaths.size});
        process.exitCode = !passed || pendingMedia || unexpected || directPaths.size !== count ||
          sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
        return;
      }
      if (manualRange) {
        const count = exitManualRange ? 2 : 3;
        const retries = nativePlaybackDiagnostics.filter(e => e.event === "retry");
        const target = retries.find(e => e.attempt === 2)?.currentTime;
        const passed = validPlaybackSession(playbackId) && nativePlaybackGrants.length === count &&
          nativePlaybackGrants.every((g, i) => g.id === playbackId && g.attempt === i + 1) &&
          nativePlaybackDiagnostics.every(e => e.playbackSessionId === playbackId) &&
          retries.length === count - 1 && (doubleReconnect ? target === 3610 : target >= 2160 && target < 2190) &&
          retries.every(e => e.currentTime === target && e.retryKind === (doubleReconnect || e.attempt === 2 ? "manual" : "automatic")) &&
          calls.has("second-range") && events.includes("1:stalled") && !events.includes("2:recovered") &&
          nativePlaybackDiagnostics.filter(e => e.event === "error").length === (exitManualRange || doubleReconnect ? 0 : 1) &&
          (exitManualRange || (events.includes("3:recovered") &&
            (doubleReconnect || nativePlaybackDiagnostics.some(e => e.attempt === 2 && e.failureReason === "seekTimeout"))));
        console.log({events, target, passed, pendingMedia, unexpected, grants:directPaths.size});
        process.exitCode = !passed || pendingMedia || unexpected || directPaths.size !== count ||
          sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
        return;
      }
      if (zeroReplacement) {
        const retries = nativePlaybackDiagnostics.filter(e => e.event === "retry");
        const failures = nativePlaybackDiagnostics.filter(e => e.event === "error");
        const attempts = externalPause ? 4 : 3;
        const ok = nativePlaybackGrants.length === attempts && nativePlaybackGrants.every((g, i) =>
          g.id === playbackId && g.attempt === i + 1) && retries.length === attempts - 1 &&
          nativePlaybackDiagnostics.every(e => e.playbackSessionId === playbackId) &&
          nativePlaybackGrants.slice(1).every(({attempt}) => retries.some(e =>
            e.attempt === attempt && e.currentTime === 0 && e.retryKind === (attempt === 4 ? "manual" : "automatic"))) &&
          failures.length === attempts - 1 && nativePlaybackGrants.slice(0, -1).every(({attempt}) =>
            failures.some(e => e.attempt === attempt && e.failureReason === (attempt === 1 ? "seekTimeout" : "loadTimeout"))) &&
          calls.has("cancelled-slow-replacement") && events.includes(attempts + ":recovered");
        console.log({events, ok, unexpected, active:sessions.size});
        process.exitCode = !ok || unexpected || sessions.size ? 1 : (code ?? 1);
        return;
      }
      if (slowReplacement) {
        const attempts = manualRecovery ? 4 : 3;
        // The paused fallback test closes and relaunches without pressing Play.
        const expectRecovery = !pausedReturn && (!exhaustReplacement || manualRecovery);
        const grants = nativePlaybackGrants.slice(0, attempts);
        const diagnostics = nativePlaybackDiagnostics.filter(e => e.playbackSessionId === playbackId);
        const events = diagnostics.map(e => e.attempt + ":" + e.event);
        const replay = nativePlaybackGrants[attempts];
        const replayEvents = nativePlaybackDiagnostics.filter(e => e.playbackSessionId !== playbackId);
        const replayOK = reopenAfterLimit
          ? issuedLogins === 1 && checkedLogins === 2 && nativePlaybackGrants.length === attempts + 1 && validPlaybackSession(replay?.id) &&
            replay.id !== playbackId && replay.attempt === 1 &&
            replayEvents.some(e => e.event === "loadstart") &&
            replayEvents.every(e => e.playbackSessionId === replay.id && e.attempt === 1 && !["error", "retry"].includes(e.event))
          : !replay && !replayEvents.length;
        const retries = diagnostics.filter(e => e.event === "retry");
        const target = retries[0]?.currentTime;
        const timeout = diagnostics.find(e => e.attempt === 2 && e.event === "error");
        // Delivery order can vary across requests. Check each attempt independently.
        const once = name => events.filter(event => event === name).length === 1;
        const recovered = events.includes(`${attempts}:recovered`);
        const passed = replayOK && (!pausedReturn || (issuedLogins === 1 && checkedLogins === 2)) && validPlaybackSession(playbackId) && grants.length === attempts &&
          grants.every((g,i) => g.id === playbackId && g.attempt === i + 1) &&
          diagnostics.every(e => e.playbackSessionId === playbackId) &&
          (!rangeTimeout || diagnostics.some(e => e.attempt === 1 && e.event === "stalled" && e.currentTime === target)) &&
          diagnostics.some(e => e.attempt === 1 && e.failureReason === "seekTimeout" && e.currentTime === target) &&
          diagnostics.filter(e => e.attempt === 2 && e.event === "error").length === 1 &&
          timeout?.failureReason === (swipeGrantDisconnect ? "network" : rangeTimeout ? "seekTimeout" : "loadTimeout") &&
          timeout.currentTime === target && (!rangeTimeout || (calls.has("second-range") && !events.includes("2:recovered"))) &&
          retries.length === attempts - 1 && retries.every(e =>
            e.retryKind === (e.attempt === 4 ? "manual" : "automatic") &&
            (returnBeforeJump && e.attempt === 4 ? e.currentTime >= 0 && e.currentTime < 30 : e.currentTime === target)) &&
          grants.every(({attempt}) =>
            (disconnectGrant(attempt) ? !events.includes(`${attempt}:loadstart`) : once(`${attempt}:loadstart`)) &&
            (attempt === 1 || once(`${attempt}:retry`))) &&
          diagnostics.filter(e => e.event === "error").length === (exhaustReplacement ? 3 : 2) &&
          diagnostics.filter(e => e.event === "recovered").length === Number(expectRecovery) &&
          recovered === expectRecovery &&
          target >= 2160 && target < 2190 && (exhaustReplacement ?
            diagnostics.some(e => e.attempt === 3 && e.failureReason === (pausedGrantLimit ? "network" : "loadTimeout") && e.currentTime === target)
            && !events.includes("3:recovered") : events.includes("3:recovered"));
        if (rangeTimeout) console.log({secondRange: calls.has("second-range"),
          attempts: diagnostics.map(e => [e.attempt, e.event, e.currentTime, e.failureReason])});
        console.log({events, target, recovered, passed, pendingMedia, unexpected, grants:directPaths.size, replayOK, issuedLogins, checkedLogins});
        process.exitCode = !passed || (!swipeGrantDisconnect && !rangeTimeout && !calls.has("cancelled-slow-replacement")) || !blockedCount ||
          pendingMedia || unexpected || directPaths.size !== attempts + Number(reopenAfterLimit) - Number(swipeGrantDisconnect) - Number(pausedGrantLimit) || sessions.size || !calls.has("logout") ? 1 : (code ?? 1);
        return;
      }
      if (denyReplacement) {
        const bounded = validPlaybackSession(playbackId) && nativePlaybackGrants.length === 2 &&
          nativePlaybackGrants.every((grant, i) => grant.id === playbackId && grant.attempt === i + 1) &&
          rejectedPaths.size === 2 && events.filter(e => e.endsWith(":retry")).length === 1 &&
          ["1:playing", "1:error", "2:retry", "2:error"].every(e => events.includes(e));
        console.log({bounded, events, pendingMedia, unexpected, grants: directPaths.size});
        process.exitCode = !bounded || pendingMedia || unexpected || directPaths.size !== 2 ||
          sessions.size || !calls.has("logout") || !calls.has("range") ? 1 : (code ?? 1);
        return;
      }
      if (undoBlockedScrub) {
        const single = validPlaybackSession(playbackId) && nativePlaybackGrants.length === 1 &&
          nativePlaybackGrants[0].attempt === 1 && requestedEpisodes.join() === "demo/episode" &&
          nativePlaybackDiagnostics.every(event => event.playbackSessionId === playbackId &&
            event.attempt === 1 && !["retry", "error"].includes(event.event)) && events.includes("1:playing");
        if (undoPausedSwipe && !blockedTail) unexpected++;
        console.log({blockedTail, blockedCount, pendingMedia, grants: directPaths.size, unexpected, single, events});
        process.exitCode = !single || !blockedCount || pendingMedia || directPaths.size !== 1 ||
          redirectFailures() || unexpected || sessions.size || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
        return;
      }
      if (delayedEnd) {
        const resume = nativePlaybackDiagnostics.find(e => e.playbackSessionId === secondId && e.event === "loadstart");
        console.log({resumedAfterDelayedEnd: resume?.currentTime});
        if (resume?.currentTime !== 3610) unexpected++;
      }
      if (partialJump) {
        const stalled = nativePlaybackDiagnostics.find(e => e.playbackSessionId === playbackId && e.event === "stalled");
        const resume = nativePlaybackDiagnostics.find(e => e.playbackSessionId === secondId && e.event === "loadstart");
        console.log({stalledClock: stalled?.currentTime, resumedAt: resume?.currentTime});
        if (!(resume?.currentTime >= 2160 && resume.currentTime < 2190 && stalled?.currentTime > resume.currentTime + 0.04)) unexpected++;
      }
      const correlated = exitPendingSeek ?
        (!terminatePendingSwipe || (issuedLogins === 1 && checkedLogins === 2)) &&
        nativePlaybackGrants.length === 2 && playbackId !== secondId &&
        nativePlaybackGrants.every(grant => validPlaybackSession(grant.id) && grant.attempt === 1) &&
        nativePlaybackDiagnostics.every(event => [playbackId, secondId].includes(event.playbackSessionId) &&
          event.attempt === 1 && !["retry", "error"].includes(event.event)) &&
        observed(playbackId, "playing") && observed(playbackId, "stalled") && observed(secondId, "playing")
        : mac || (validPlaybackSession(playbackId) &&
        nativePlaybackGrants.every((grant, index) => grant.id === playbackId && grant.attempt === index + 1) &&
        nativePlaybackDiagnostics.every(event => event.playbackSessionId === playbackId) &&
        (pausedSeekReconnect && !expiredSwipe
          ? !events.includes("1:error") && nativePlaybackDiagnostics.some(event =>
              event.event === "retry" && event.retryKind === "manual" &&
              (pausedSwipeReconnect ? event.currentTime >= 2160 && event.currentTime < 2175 :
               pausedScrubReconnect ? Math.abs(event.currentTime - 3624 * 0.72) < 24 : event.currentTime === 3610))
          : events.includes("1:error") && (!(playingSwipeReconnect || expiredSwipe) || nativePlaybackDiagnostics.some(event =>
              event.event === "retry" && event.retryKind === "automatic" &&
              event.currentTime >= swipeSeconds && event.currentTime < swipeSeconds + 30))) &&
        ["1:playing", ...(expiredSwipe ? [] : ["1:stalled"]), "2:retry", "2:recovered"].every(event => events.includes(event)));
      if (expiredSwipe) {
        const retries = nativePlaybackDiagnostics.filter(event => event.event === "retry");
        const expected = repeatSwipe ? 2 : 1;
        if (rejectedPaths.size !== expected || retries.length !== expected) unexpected++;
        if (repeatSwipe && (!events.includes("2:error") || !events.includes("3:recovered") ||
            !retries.some(e => e.attempt === 3 && e.retryKind === "automatic" && e.currentTime >= 1200 && e.currentTime < 1230))) unexpected++;
        console.log("Expired swipe retry seconds", retries.map(e => e.currentTime));
      }
      console.log({rejectedRanges, blockedCount, pendingMedia, grants: directPaths.size, sourcesRead: readEpisodes.size, unexpected, correlated, events});
      process.exitCode = !correlated || !blockedCount || pendingMedia || !readEpisodes.size || directPaths.size !== (repeatSwipe ? 3 : 2) || unexpected ||
        redirectFailures() || sessions.size || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (seekHang) {
      console.log({blockedCount, failedRenewal, pendingMedia, waitMs});
      if (!blockedCount || pendingMedia || !(waitMs >= 27000 && waitMs < 35000)) {
        process.exitCode = 1;
        return;
      }
    }
    if (retryPlayer && !failedRenewal) {
      process.exitCode = 1;
      return;
    }
    if (midstream) {
      if (lockedFailure) {
        const retries = nativePlaybackDiagnostics.filter(event => event.event === "retry");
        const session = nativePlaybackGrants[0]?.id;
        const last = nativePlaybackGrants[2];
        if (dockCancelRetry) {
          const reopened = nativePlaybackGrants[3];
          if (dockRestartRetry && requestedEpisodes.join() !== "demo/episode,demo/episode") unexpected++;
          if (dockReplaceRetry && requestedEpisodes.join() !== "demo/episode,demo/next") unexpected++;
          console.log({abortedGrants, grantAttempts, freshSession: reopened?.id !== session});
          if (abortedGrants !== 1 || grantAttempts !== 1 || !reopened?.id || reopened.id === session) unexpected++;
        }
        if (!session || nativePlaybackGrants[1]?.id !== session || !last?.id ||
            (last.id === session) === leaveFailure ||
            nativePlaybackGrants.map(grant => grant.attempt).join() !== (leaveFailure ? "1,2,1" : dockCancelRetry ? "1,2,3,1" : "1,2,3") ||
            retries.map(event => event.retryKind).join() !== (leaveFailure ? "automatic" : "automatic,manual") ||
            retries.some(event => event.playbackSessionId !== session || !(event.currentTime >= 2)) ||
            (!leaveFailure && retries[0].currentTime !== retries[1].currentTime)) unexpected++;
        console.log({retries:retries.map(event => [event.retryKind, event.currentTime])});
      }
      if (cancelReconnect) {
        if (replaceReconnect && requestedEpisodes.join() !== "demo/episode,demo/next") unexpected++;
        console.log({abortedGrants, grantAttempts});
        if (abortedGrants !== 1 || grantAttempts !== 1 || !nativePlaybackGrants[2]?.id ||
            nativePlaybackGrants[2].id === nativePlaybackGrants[0]?.id) unexpected++;
      }
      if (reconnect && (nativePlaybackGrants.length !== (cancelReconnect ? 3 : 2) ||
          nativePlaybackGrants[0].id !== nativePlaybackGrants[1].id ||
          nativePlaybackGrants.map(grant => grant.attempt).join() !== (cancelReconnect ? "1,2,1" : "1,2"))) unexpected++;
      if (reconnect) {
        const attempts = nativePlaybackDiagnostics.filter(event => event.event === "retry");
        const retry = attempts[0];
        if (attempts.length !== 1 || retry.retryKind !== "manual" || retry.attempt !== 2 ||
            retry.playbackSessionId !== nativePlaybackGrants[0]?.id || !(retry.currentTime >= 2)) unexpected++;
        console.log({retryAt:retry?.currentTime, kind:retry?.retryKind});
      }
      if (secondBuffer) {
        const retries = nativePlaybackDiagnostics.filter(event => event.event === "retry");
        console.log("Buffer retries", retries.map(event => [event.attempt, event.retryKind, event.currentTime]));
        if (briefMediaFailure || laterMediaFailure) {
          const errors = nativePlaybackDiagnostics.filter(event => event.event === "error");
          console.log("Media interruptions", errors.map(event => [event.attempt, event.failureReason, event.currentTime]));
          if (errors.length !== 2 || !["bufferTimeout", "failed"].every((reason, index) =>
            errors.some(event => event.attempt === index + 1 && event.failureReason === reason &&
              event.playbackSessionId === nativePlaybackGrants[0]?.id &&
              event.currentTime === retries[index]?.currentTime)) ||
            !nativePlaybackDiagnostics.some(event => event.event === "recovered" && event.attempt === 3)) unexpected++;
        }
        const expectedKinds = thirdBuffer ? "automatic,automatic,manual" : briefBuffer ? "automatic,manual" : "automatic,automatic";
        if (nativePlaybackGrants.map(grant => grant.attempt).join() !== (thirdBuffer ? "1,2,3,4" : "1,2,3") ||
            new Set(nativePlaybackGrants.map(grant => grant.id)).size !== 1 ||
            retries.map(event => event.retryKind).join() !== expectedKinds ||
            retries.some((event, i) => event.attempt !== i + 2 || event.playbackSessionId !== nativePlaybackGrants[0]?.id) ||
            !(retries[1].currentTime > retries[0].currentTime) ||
            (retries[1].currentTime - retries[0].currentTime >= 30) === briefBuffer ||
            (thirdBuffer && !(retries[2].currentTime - retries[1].currentTime >= 30))) unexpected++;
      }
      if (exitPausedBuffer) {
        const attempts = nativePlaybackGrants.map(grant => grant.attempt);
        const sessions = new Set(nativePlaybackGrants.map(grant => grant.id));
        console.log({attempts, distinctSessions: sessions.size, pendingMedia});
        if (attempts.join() !== "1,1" || sessions.size !== 2 || pendingMedia ||
            nativePlaybackDiagnostics.some(event => event.event === "retry")) unexpected++;
      }
      if (pauseMidstream) console.log("Midstream events", nativePlaybackDiagnostics.map(event => event.event));
      if (pauseMidstream && (nativePlaybackGrants.length !== 1 || nativePlaybackGrants[0].attempt !== 1 ||
          !nativePlaybackDiagnostics.some(event => event.event === "playing") ||
          nativePlaybackDiagnostics.some(event => event.event === "retry"))) unexpected++;
      console.log({resumedBytes, grants:directPaths.size, unexpected});
      process.exitCode = !releaseAt || !resumedBytes || directPaths.size !== (thirdBuffer ? 4 : secondBuffer ? 3 : refreshBuffer ? 2 : 1) || unexpected ||
        redirectFailures() || sessions.size || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (renewAddress) {
      const grants = nativePlaybackGrants;
      const retry = nativePlaybackDiagnostics.filter(e => e.event === "retry");
      const last = grants[3];
      console.log({attempts:grants.map(g => g.attempt), abortedGrants, issued:directPaths.size,
        position:retry[0]?.currentTime, requestedEpisodes, unexpected, active:sessions.size});
      process.exitCode = grants.map(g => g.attempt).join() !== "1,1,1,2" || !last?.id ||
        last.id !== grants[2].id || retry.length !== 1 || retry[0].retryKind !== "manual" ||
        retry[0].playbackSessionId !== last.id || !(retry[0].currentTime >= 1) ||
        abortedGrants !== 2 || directPaths.size !== 2 || unexpected || sessions.size ||
        redirectFailures() || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (slowGrant) {
      console.log({grantAttempts, abortedGrants, issued: directPaths.size, unexpected, active: sessions.size});
      process.exitCode = grantAttempts !== 2 || abortedGrants !== 1 || directPaths.size !== 1 ||
        unexpected || sessions.size || redirectFailures() || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (resumeReconnect) {
      const [initial, resume, retry] = nativePlaybackGrants;
      const retries = nativePlaybackDiagnostics.filter(event => event.event === "retry");
      const event = retries[0];
      const load = nativePlaybackDiagnostics.find(e => e.playbackSessionId === resume?.id && e.event === "loadstart" && e.attempt === 1);
      const reloaded = nativePlaybackDiagnostics.find(e => e.playbackSessionId === resume?.id && e.event === "loadstart" && e.attempt === 2);
      console.log({resumeAt:load?.currentTime, retryAt:event?.currentTime, reloadedAt:reloaded?.currentTime, kind:event?.retryKind});
      if (!initial?.id || !resume?.id || initial.id === resume.id || retry?.id !== resume.id ||
          nativePlaybackGrants.map(g => g.attempt).join() !== "1,1,2" || retries.length !== 1 ||
          event.retryKind !== "manual" || event.playbackSessionId !== resume.id || event.attempt !== 2 ||
          !(load?.currentTime >= 8) || event.currentTime !== load.currentTime || reloaded?.currentTime !== load.currentTime) unexpected++;
    }
    if (slowStart) {
      console.log({delayed:delayed.size, cancelledStart});
      if (!cancelledStart || delayed.size !== 2) { process.exitCode = 1; return; }
    }
    if (macStream && grantHold) {
      console.log({grantAttempts, waitMs});
      if (grantAttempts !== 3 || waitMs < 0) unexpected++;
    }
    if (macGrantDisconnect) {
      const [initial, interrupted, recovered] = nativePlaybackGrants;
      console.log("Mac grant attempts", nativePlaybackGrants.map(g => g.attempt));
      if (nativePlaybackGrants.length !== 3 || !validPlaybackSession(interrupted.id) ||
          initial.id === interrupted.id || interrupted.id !== recovered.id ||
          nativePlaybackGrants.map(g => g.attempt).join() !== "1,1,2") unexpected++;
    }
    if (macStream || directCatalog || embeddedOnly || hourCheck || slowStart) {
      console.log({direct: directPaths.size, requestedEpisodes, redirected: redirected.size, unexpected, rejectedRanges, ranged: calls.has("range")});
      process.exitCode = redirectFailures() || (nextPlayback ? nextFailed() : directPaths.size !== (embeddedOnly || renew || resumeReconnect ? 3 : 2)) || (renew && !(seekHang ? blockedCount : rejectedRanges)) || unexpected || sessions.size ||
        nextAdmissions || !calls.has("range") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (resumeOnly) {
      const devices = resumeMembers.size;
      console.log({devices, resumeReads, resumeWrites, nextPreviews, nextAdmissions, opened, activeSessions: sessions.size});
      process.exitCode = !devices || expected !== devices * 2 || movedMembers.size !== devices ||
        resumeWrites || resumeReads < devices * 5 || unexpected || directPaths.size !== devices || !calls.has("range") || nextAdmissions ||
        sessions.size || seats.size || opened ? 1 : (code ?? 1);
      return;
    }
    if (syncCheck) {
      console.log({ syncedEntryCounts: [...synced.values()] });
      if (synced.size !== expected || [...synced.values()].some(items => !items.includes(1) || items.at(-1) !== 0)) {
        console.error("Missing synchronized progress or completion");
        process.exitCode = 1;
        return;
      }
    }
    const changes = [...shelves.values()].filter(s => s.revision !== "0");
    console.log({ shelfScenarios: changes.length, activeSessions: sessions.size });
    if (changes.some(s => s.revision !== "4" || s.entries.length) ||
        ((mac || shelfOnly) && changes.length === 0)) {
      console.error("Incomplete collection lifecycle.");
      process.exitCode = 1;
      return;
    }
    if (specsOnly) {
      console.log({nextPreviews, opened, outstanding: seats.size});
      process.exitCode = sessions.size || seats.size || opened || !calls.has("specs") || calls.has("unexpected-admission")
        || unexpected || directPaths.size || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (showcaseOnly) {
      console.log({ posterRequests: [...posterCounts.values()] });
      process.exitCode = sessions.size || seats.size || opened || !calls.has("showcase-detail") || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (searchTabs) {
      console.log({issuedLogins, loginLogouts, unexpected, active:sessions.size});
      process.exitCode = sessions.size || unexpected || issuedLogins !== 2 || loginLogouts !== 2 || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (discoverRefresh) {
      console.log({batches: discoverySeeds.size, unexpected, active:sessions.size});
      process.exitCode = sessions.size || unexpected || discoverySeeds.size !== 4 || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (pullOnly) {
      console.log({refreshAttempts, unexpected});
      process.exitCode = sessions.size || seats.size || opened || unexpected || refreshAttempts !== 4 || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (detailDelay) {
      console.log({detailAttempts, otherDetails, unexpected, active: sessions.size});
      process.exitCode = unexpected || sessions.size || !calls.has("logout") ||
        detailAttempts !== 3 || otherDetails !== 1 ? 1 : (code ?? 1);
      return;
    }
    if (pageDelay) {
      console.log({delayedQueries, browseOffsets, unexpected, active: sessions.size});
      process.exitCode = unexpected || sessions.size || !calls.has("logout") ||
        delayedQueries.join() !== "a+b" || browseOffsets.join() !== "0,1,1" ? 1 : (code ?? 1);
      return;
    }
    if (searchDelay) {
      console.log({delayedQueries, browseOffsets, unexpected, active: sessions.size});
      process.exitCode = unexpected || sessions.size || !calls.has("logout") ||
        delayedQueries.join() !== "lake,lakes" || browseOffsets.join() !== "0,1" ? 1 : (code ?? 1);
      return;
    }
    if (browseOnly) {
      console.log({browseCalls: [...browseCalls]});
      process.exitCode = sessions.size || seats.size || opened || refreshAttempts !== 2 || browseCalls.size !== 4 || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (shelfOnly && expected === 1 && calls.has("/api/auth/email-login") && !unexpected) {
      process.exitCode = sessions.size || seats.size || opened || !calls.has("logout") ? 1 : (code ?? 1);
      return;
    }
    if (mac) {
      const requests = [...posterCounts.values()].reduce((total, counts) => total + (counts["/api/posters/lake"] ?? 0), 0);
      console.log({ posterRequests: requests });
      process.exitCode = requests !== 1 || sessions.size || unexpected || directPaths.size !== 1 || !calls.has("range") ? 1 : (code ?? 1);
      return;
    }
    console.log({ nextPreviews, nextAdmissions });
    if (nextPreviews < expected || nextAdmissions) {
      process.exitCode = 1;
      return;
    }
    console.log({ expected, opened, released, cancelled, heartbeats, outstanding: seats.size, range: calls.has("range") });
    if (sessions.size || seats.size || expected === 0 || opened !== expected * 3 || released !== expected * 5 || cancelled !== expected || heartbeats < expected || !["range", "logout", "poster", "/api/auth/login", "/api/auth/email-login"].every(key => calls.has(key))) {
      console.error("Incomplete session, playback or ticket lifecycle.");
      process.exitCode = 1;
    } else process.exitCode = code ?? 1;
  });
});
