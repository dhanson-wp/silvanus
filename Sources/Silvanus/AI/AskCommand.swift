import Foundation
import SilvanusKit

/// Headless check of the local model, before any window opens.
///
///   APP_ASK=<question> Silvanus
/// loads the model file (Settings' choice, one Silvanus downloaded, or APP_MODEL_FILE),
/// prints its answer and how long it took, and quits. APP_ASK_FILE=<text file> adds that
/// file's text after the question. Touches no meetings.
///
///   APP_STORE=<dir> APP_MODEL_FILE=<gguf> APP_TODOS=<meeting id> Silvanus
/// writes that meeting's to-do list from its transcript, prints it, and quits. APP_SUMMARY=1
/// adds the summary on the same load; APP_AFTER_CALL=1 writes both from one request instead,
/// as after a call. Each prints its timings.
///
///   APP_STORE=<dir> APP_MODEL_DOWNLOAD=small Silvanus     (or 12b)
/// downloads that model into <dir>/models with the app's downloader, printing its
/// progress, the checked size and SHA-256, and the file's path, then quits. Run again
/// after stopping it and it picks up where it stopped. This one uses the network.
enum AskCommand {
    static func runIfRequested() -> Int32? {
        let env = ProcessInfo.processInfo.environment
        if let id = env["APP_TODOS"], !id.isEmpty { return todos(id) }
        if let name = env["APP_MODEL_DOWNLOAD"], !name.isEmpty { return download(name) }
        guard let question = env["APP_ASK"], !question.isEmpty else { return nil }
        setvbuf(stdout, nil, _IOLBF, 0)
        var user = question
        if let path = env["APP_ASK_FILE"], !path.isEmpty {
            guard let text = try? String(contentsOfFile: (path as NSString).expandingTildeInPath, encoding: .utf8) else {
                print("ASK FAIL no text file at that path")
                return 1
            }
            user += "\n\n" + text
        }
        guard let file = LocalModel.file() else {
            print("ASK FAIL \(LocalModelError.noModel.localizedDescription)")
            return 1
        }
        var code: Int32?
        Task {
            do {
                let clock = ContinuousClock()
                let load = try await clock.measure { try await LocalModel.shared.load(file.url) }
                print("ASK model \(file.name) loaded in \(seconds(load)) s")
                var answer = ""
                let run = try await clock.measure { answer = try await LocalModel.shared.answer(user: user) }
                print("ASK answered in \(seconds(run)) s")
                print(answer)
                await LocalModel.shared.unload()
                code = answer.isEmpty ? 1 : 0
            } catch {
                print("ASK FAIL \(error.localizedDescription)")
                code = 1
            }
        }
        while code == nil { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return code ?? 1
    }

    /// APP_STORE=<dir> APP_MODEL_FILE=<gguf> APP_TODOS=<meeting id>: writes that meeting's
    /// to-dos from its transcript with the model, prints them, and quits. APP_SUMMARY=1 then
    /// writes its summary too, on the same load, as the after-call pass does. Prints how long
    /// the load, each request's reading and writing, and the whole run took.
    private static func todos(_ id: String) -> Int32 {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("TODOS refused: set APP_STORE")
            return 1
        }
        var code: Int32?
        Task(priority: .utility) {
            let clock = ContinuousClock()
            let started = clock.now
            func at() -> String { seconds(started.duration(to: clock.now)) }
            func timings(_ label: String) async {
                let t = await LocalModel.shared.lastTimings
                print(String(format: "TIMING %@ read %d tokens in %.1f s, wrote %d in %.1f s", label,
                             t.promptTokens, t.promptSeconds, t.answerTokens, t.answerSeconds))
            }
            do {
                let library = MeetingLibrary(root: Store.root)
                let ask: TodoWriter.Ask = { try await LocalModel.ask(system: $0, user: $1) }
                if ProcessInfo.processInfo.environment["APP_AFTER_CALL"] != nil {
                    // As after a call: both from one request.
                    let both = try await AfterCallWriter.write(id: id, library: library, ask: ask)
                    await timings("to-dos and summary")
                    print("AFTER-CALL done at \(at()) s")
                    print(both.map { $0.todo + "\n" + $0.summary } ?? "no transcript")
                    await LocalModel.release()
                    print("TIMING model loaded \(await LocalModel.shared.loads) time(s); whole run \(at()) s")
                    code = both == nil ? 1 : 0
                    return
                }
                let saved = try await TodoWriter.write(id: id, library: library, ask: ask)
                await timings("to-dos")
                print("TODOS done at \(at()) s")
                print(saved ?? "no transcript")
                if saved != nil, ProcessInfo.processInfo.environment["APP_SUMMARY"] != nil {
                    let summary = try await SummaryWriter.write(id: id, library: library, ask: ask)
                    await timings("summary")
                    print("SUMMARY done at \(at()) s")
                    print(summary ?? "no transcript")
                }
                await LocalModel.release()
                print("TIMING model loaded \(await LocalModel.shared.loads) time(s); whole run \(at()) s")
                code = saved == nil ? 1 : 0
            } catch {
                await LocalModel.release()
                print("TODOS FAIL \(error.localizedDescription)")
                code = 1
            }
        }
        while code == nil { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return code ?? 1
    }

    /// APP_STORE=<dir> APP_MODEL_DOWNLOAD=<small or 12b>: downloads that model into the
    /// store's models folder, printing progress, and quits.
    private static func download(_ name: String) -> Int32 {
        setvbuf(stdout, nil, _IOLBF, 0)
        guard Store.isOverridden else {
            print("DOWNLOAD refused: set APP_STORE")
            return 1
        }
        guard let model = LocalModelCatalog.all.first(where: { $0.id == name.lowercased() }) else {
            print("DOWNLOAD FAIL no model named \(name): use \(LocalModelCatalog.all.map(\.id).joined(separator: " or "))")
            return 1
        }
        let folder = SummaryModels.defaultFolder
        let already = ModelDownloader.partialBytes(model, in: folder)
        print("DOWNLOAD \(model.name) (\(model.bytes) bytes) into \(folder.path)")
        if already > 0 { print("DOWNLOAD resuming at \(already) bytes (\(LocalModelCatalog.progress(already, of: model.bytes)))") }
        var code: Int32?
        Task {
            do {
                let started = Date()
                // A line for about every 100 MB.
                let file = try await ModelDownloader.download(model, into: folder, progressStep: 100_000_000) { event in
                    switch event {
                    case let .progress(bytes):
                        print("DOWNLOAD progress \(bytes) bytes, \(LocalModelCatalog.progress(bytes, of: model.bytes)) at \(Int(Date().timeIntervalSince(started))) s")
                    case .checking:
                        print("DOWNLOAD checking size and SHA-256")
                    }
                }
                print("DOWNLOAD checked \(model.bytes) bytes, sha256 \(model.sha256)")
                print("DOWNLOAD done in \(Int(Date().timeIntervalSince(started))) s: \(file.path)")
                code = 0
            } catch {
                print("DOWNLOAD FAIL \(error.localizedDescription)")
                code = 1
            }
        }
        while code == nil { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }
        return code ?? 1
    }

    nonisolated private static func seconds(_ d: Duration) -> String {
        String(format: "%.1f", Double(d.components.seconds) + Double(d.components.attoseconds) / 1e18)
    }
}
