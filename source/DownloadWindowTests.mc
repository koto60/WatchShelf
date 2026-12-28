using Toybox.Application;
using Toybox.Test;

// "Download ahead" on a 10 hour book: 200 parts of 180 s, 2 hours is 40 parts.
// Real callback chains and Storage run below; only transport is replaced.
(:test)
module WindowFixtures {
    const BOOK = "__ws_pod_manual"; // PodcastFixtures.MANUAL, so its clear() covers it

    function clear() {
        PodcastFixtures.clear();
        Application.Storage.deleteValue(Store.AHEAD_HOURS);
    }
    function queue(seconds) {
        clear();
        Test.assertMessage(DownloadWindow.setHours(2), "2 hours set");
        var data = PodcastFixtures.files(); data["files"][0]["duration"] = seconds;
        Test.assertMessage(Downloads.queue(BOOK, 100, data, false) == null, "queued");
    }
    function start() {
        var delegate = new DeleteHarness();
        delegate.defer = false;
        delegate.onStartSync();
        return delegate;
    }
    // Answer every audio request until the sync asks for no more.
    function drain(delegate) {
        var answered = 0;
        while ((answered < delegate.audio) && (answered < 300)) {
            answered += 1;
            delegate.callback.invoke(200, new PodcastFakeAudio());
        }
    }
    function job() { return JobStore.get(BOOK); }
}

(:test)
function windowStopsAtTheHoursThenWaits(logger) {
    WindowFixtures.queue(36000);
    var delegate = WindowFixtures.start();
    WindowFixtures.drain(delegate);
    Test.assertEqual(BookStore.count(WindowFixtures.BOOK), 40);
    Test.assertEqual(WindowFixtures.job()["done"], 40);
    delegate.progressWorker.respond(200, {});
    Test.assertEqual(delegate.completed, 1);
    Test.assertMessage(!delegate.isSyncNeeded(), "a waiting job asks for no sync");
    Test.assertEqual(new DownloadedMenu().findItemById("clearqueue"), -1);
    JobStore.clearAll();
    Test.assertMessage(WindowFixtures.job() != null, "Clear queue keeps a waiting job");
    WindowFixtures.clear();
    return true;
}

// An hour in: parts up to 10 minutes back go, the next hour comes.
(:test)
function windowMovesWithTheListener(logger) {
    WindowFixtures.queue(36000);
    WindowFixtures.drain(WindowFixtures.start());
    Progress.record(WindowFixtures.BOOK, 3600, 100, false);
    WindowFixtures.drain(WindowFixtures.start());
    Test.assertEqual(BookStore.firstHeld(WindowFixtures.BOOK), 16);
    Test.assertEqual(BookStore.lastHeld(WindowFixtures.BOOK), 59);
    Test.assertEqual(BookStore.count(WindowFixtures.BOOK), 44);
    WindowFixtures.clear();
    return true;
}

// Listening on the phone moves the position in the sync's own progress exchange.
(:test)
function windowFollowsAPositionFromTheServer(logger) {
    WindowFixtures.queue(36000);
    WindowFixtures.drain(WindowFixtures.start());
    var delegate = WindowFixtures.start();
    Test.assertEqual(delegate.audio, 0);
    delegate.progressWorker.respond(200, PodcastFixtures.remote(20000, 200, false));
    Test.assertMessage(delegate.lastUrl.find("start=19260") != null, "skips the parts heard on the phone");
    WindowFixtures.drain(delegate);
    Test.assertEqual(BookStore.firstHeld(WindowFixtures.BOOK), 107);
    Test.assertEqual(BookStore.lastHeld(WindowFixtures.BOOK), 150);
    WindowFixtures.clear();
    return true;
}

(:test)
function windowEndsWithTheBook(logger) {
    WindowFixtures.queue(36000);
    Progress.record(WindowFixtures.BOOK, 35000, 100, false);
    WindowFixtures.drain(WindowFixtures.start());
    Test.assertEqual(BookStore.lastHeld(WindowFixtures.BOOK), 199);
    Test.assertMessage(WindowFixtures.job() == null, "nothing left to wait for");
    WindowFixtures.clear();
    return true;
}

// The open job must not save one speed's audio among another's.
(:test)
function windowJobFollowsASpeedSwitch(logger) {
    WindowFixtures.queue(36000);
    WindowFixtures.drain(WindowFixtures.start());
    BookStore.beginVariant(WindowFixtures.BOOK, 150, true);
    BookStore.saveChunk(WindowFixtures.BOOK, 0, "__window_fast_ref__");
    var job = WindowFixtures.job(); job["speed"] = 150; job["done"] = 1;
    JobStore.put(WindowFixtures.BOOK, job);
    Test.assertMessage(Downloads.switchSpeed(WindowFixtures.BOOK, 100), "1.0x is held");
    Test.assertEqual(WindowFixtures.job()["speed"], 100);
    Test.assertEqual(WindowFixtures.job()["done"], 40);
    WindowFixtures.clear();
    return true;
}

// 100 hours fits the part cap only while it is limited to a few hours.
(:test)
function windowRefusesHoursPastThePartCap(logger) {
    WindowFixtures.queue(360000);
    Test.assertMessage(!DownloadWindow.setHours(0), "whole book is over the cap");
    Test.assertEqual(DownloadWindow.hours(), 2);
    Test.assertMessage(DownloadWindow.setHours(20), "20 hours fits");
    WindowFixtures.clear();
    return true;
}
