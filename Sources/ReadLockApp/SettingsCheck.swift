#if DEBUG
import AppKit
import ReadLockCore
import WebKit

extension PageCheck {
    /// --check-settings: uses the settings page and the pause popup in a window that's never shown, and prints what happened as JSON.
    func runSettings(home: Home) {
        let model = AppModel(home: home, locker: AutoLocker(verdict: .none, seconds: 0)), page = model.settingsWindow
        if let data = try? Data(contentsOf: home.countFile), let count = try? JSONDecoder().decode(DayCount.self, from: data) { model.coordinator.restore(count, at: Date()) }
        window.setContentSize(NSSize(width: 1000, height: 740))
        let web = page.make()
        window.contentView = web
        let state = "JSON.stringify({text: document.querySelector('#sheet').innerText, marks: Object.fromEntries([...document.querySelectorAll('mark')].map(m => [m.dataset.for, m.textContent])), popup: document.querySelector('#shame').open, joke: document.querySelector('#shame').innerText, focus: document.activeElement.id, said: document.querySelector('#said').textContent, time: document.querySelector('#time').textContent, what: document.querySelector('#what').textContent, why: document.querySelector('#why').textContent, broken: !document.querySelector('#broken').hidden})"
        func pause(_ ms: Int = 120) async { try? await Task.sleep(for: .milliseconds(ms)) }
        func run(_ script: String) async { _ = await js(web, script + "; 'ran'"); await pause() }
        func post(_ message: String) async { await run("window.webkit.messageHandlers.readlock.postMessage(\(message))") }
        /// Moves a slider with the keyboard's events, then leaves it.
        func slide(_ id: String, _ value: Double) async { await run("(() => { const r = document.querySelector('#\(id)'); r.focus(); r.value = \(value); r.dispatchEvent(new Event('input')); r.blur(); })()") }
        func click(_ selector: String) async { await run("document.querySelector('\(selector)').click()") }
        func add(_ list: String, _ text: String) async { await run("(() => { const f = document.querySelector('form[data-list=\(list)]'); f.querySelector('input').value = '\(text)'; f.requestSubmit(); })()") }
        func file() -> Any { (try? Data(contentsOf: home.settingsFile)).flatMap { try? JSONSerialization.jsonObject(with: $0) } ?? "none" }
        Task { @MainActor in
            while web.isLoading || web.url == nil { await pause(50) }
            await pause(300)
            step("loaded")
            // Motion never runs in a window that's never shown, so without this everything that moves would stay at its start.
            let still = "document.head.append(Object.assign(document.createElement('style'), {textContent: '*,*::after{animation:none!important;transition:none!important}'}))"
            await run(still)
            var out: [String: Any] = ["start": await json(web, state)]; await picture(web, "settings")
            for m in ["{action: 'loosen'}", "{action: 'stay'}", "{action: 'change'}", "{action: 'change', key: 'dailyMinutes', value: 'x'}", "{action: 'change', key: 'nope', value: 1}", "'junk'"] { await post(m) }
            out["afterJunk"] = file()
            step("sent junk")
            await slide("dailyMinutes", 90); out["stricter"] = await json(web, state); out["stricterFile"] = file()
            await slide("dailyMinutes", 15); await pause(900); out["shamed"] = await json(web, state); out["shamedFile"] = file(); await picture(web, "shame")
            await run("document.querySelector('#shame').dispatchEvent(new Event('cancel', {cancelable: true}))")
            out["stayed"] = await json(web, state); out["stayedFile"] = file()
            await slide("dailyMinutes", 15); await click("#loosen"); out["loosened"] = await json(web, state); out["loosenedFile"] = file(); await picture(web, "loosened")
            await slide("maxLockMinutes", 3); out["second"] = await json(web, state); await click("#stay")
            await slide("roundsBeforeGivingUp", 11); out["never"] = await json(web, state); out["neverFile"] = file()
            await run("document.querySelector('#sheet').scrollTop = 400"); await picture(web, "settings-never")
            await slide("roundsBeforeGivingUp", 4); out["notNever"] = await json(web, state); await click("#stay"); out["stillNever"] = await json(web, state)
            await add("extraFolders", "docs/rfcs"); out["added"] = await json(web, state)
            await add("extraFolders", "/"); out["refused"] = await json(web, state)
            out["leftToFix"] = await js(web, "document.querySelector('form[data-list=extraFolders] input').value")
            await click("#quiz"); out["quizOff"] = await json(web, state)
            await click("[aria-label=\"Remove docs/rfcs\"]"); out["removing"] = await json(web, state); await click("#loosen"); out["removedFile"] = file()
            await run("document.querySelector('details').open = true; document.querySelector('#sheet').scrollTop = 560"); await picture(web, "folders")
            await run("document.querySelector('#sheet').scrollTop = 99999"); await picture(web, "fine-print")
            step("used the settings")

            if ProcessInfo.processInfo.environment["READLOCK_PICTURES"] != nil {      // the one in the README
                await slide("dailyMinutes", 60); await click("#quiz")
                await run("document.querySelector('details').open = false; document.querySelector('#sheet').scrollTop = 0; said('')")
                await run("(() => { const r = document.querySelector('#wordsPerMinute'); r.dispatchEvent(new Event('pointerdown')); r.value = 900; r.dispatchEvent(new Event('input')); })()")
                var fast = Settings(); fast.wordsPerMinute = 900
                if let joke = shame(from: Settings(), to: fast, facts: ShameFacts(times: 7), pick: 0) { page.call("shame", joke) }
                await pause(300); await picture(web, "speed-reader")
            }

            let popup = model.pausePopup
            popup.prepare(model.facts)
            window.setContentSize(NSSize(width: 500, height: 430))
            let alone = popup.make()
            window.contentView = alone
            while alone.isLoading || alone.url == nil { await pause(50) }
            await pause(600)
            _ = await js(alone, still + "; 'still'"); await pause()
            out["pause"] = await json(alone, "JSON.stringify({joke: document.querySelector('#shame').innerText, focus: document.activeElement.id, fits: document.querySelector('#shame').offsetHeight <= innerHeight, desk: getComputedStyle(document.querySelector('.desk')).display})"); await picture(alone, "pause")
            _ = await js(alone, "document.querySelector('#loosen').click(); 'clicked'"); await pause()
            out["paused"] = model.pausedUntil != nil
            withExtendedLifetime(model) { finish(out) }      // a web view doesn't keep what it talks to
        }
    }
}
#endif
