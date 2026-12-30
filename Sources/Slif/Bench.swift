// Measures speed, tokens and cost on made-up messages.
//   Slif --bench        shows the plan and an estimate, sends nothing
//   Slif --bench --run  sends them to Claude with your key, which costs a little money
import Foundation
import SlifCore

enum Bench {
    /// US dollars per million tokens: input, output. From Anthropic's price list, December 2026.
    static let prices: [String: (Double, Double)] = [
        "claude-haiku-5-5": (0.10, 0.50), "claude-sonnet-5-6": (2, 10), "claude-opus-5-6": (4, 20),
    ]
    static let setups: [(model: String, effort: Claude.Effort)] = [
        ("claude-haiku-5-5", .low), ("claude-haiku-5-5", .high), ("claude-sonnet-5-6", .low), ("claude-opus-5-6", .low),
    ]
    static let samples: [(size: String, text: String)] = {
        let short = "hey, can you took a look at the report before we will send it? i think its ready"
        let medium = """
        so the demo moved to Thursday, oh and we still dont have the test data, which I asked for on monday. Because \
        of that the charts are empty. The client wants to see charts mostly. Can you help with getting the data? also \
        Thursday is at 10 not 2 as before. I can prepare the slides but i need the numbers until wednesday evening, \
        otherwise we will have to show the old ones and explain why they are not updated
        """
        // Four different paragraphs: repeated ones invite the model to merge them.
        let long = [medium, """
        about the budget, i checked with finance and they says we can only spend half of it this quarter. The rest \
        is moved to april, so we have to decide what is more important, the new servers or the training for the team
        """, """
        one more thing, Anna will be on holiday from friday until the 12th so if you need something from her please \
        ask before. I already asked her to send the access list but she didnt answered yet, I will remind her tomorrow
        """, """
        last, the office will be closed on monday because of the electricity works. Everyone can work from home, \
        just remember to take you laptop on friday. If somebody can not, let me know and we will find a other place
        """].joined(separator: "\n\n")
        return [("short", short), ("medium", medium), ("long", long)]
    }()

    @MainActor
    static func run(send: Bool) {
        let settings = Settings(readKey: false)
        let modes = [Mode.fix.id, Mode.flow.id].compactMap(settings.prompts.mode)
        let key = send ? Keychain.read() ?? "" : "dry-run"
        guard !key.isEmpty else { return print("No API key saved. Add it in Slif's settings first.") }
        let prompts = settings.prompts
        if !send {
            var total = 0.0
            for setup in setups {
                for mode in modes {
                    for sample in samples {
                        // Rough: about 3 characters per token. Output allows for the rewrite and some thinking.
                        let input = Double(prompts.system(for: mode, protected: false).count + sample.text.count) / 3
                        let output = Double(sample.text.count) / 3 + (setup.effort == .high ? 600 : 100)
                        total += cost(setup.model, input, output)
                    }
                }
            }
            print("Would send \(setups.count * modes.count * samples.count) made-up messages, estimated cost \(money(total)).")
            for mode in modes { print("Instructions for \(mode.name): \(prompts.system(for: mode, protected: false).count) characters") }
            for sample in samples { print("\(sample.size) message: \(sample.text.count) characters") }
            return print("Nothing was sent. Add --run to measure for real.")
        }
        let done = DispatchSemaphore(value: 0)
        Task.detached {
            await measure(key: key, prompts: prompts, modes: modes)
            done.signal()
        }
        done.wait()
    }

    private static func measure(key: String, prompts: Prompts, modes: [Mode]) async {
        var total = 0.0
        // "kept" is the length of the answer compared with the message: far below 1 means text was dropped.
        print("model,effort,type,size,seconds,input_tokens,output_tokens,dollars,kept")
        let only = CommandLine.arguments.firstIndex(of: "--only").flatMap { CommandLine.arguments.dropFirst($0 + 1).first }
        for setup in setups where only.map(setup.model.contains) ?? true {
            let claude = Claude(apiKey: key, model: setup.model, effort: setup.effort)
            for mode in modes {
                for sample in samples {
                    let label = "\(setup.model),\(setup.effort.rawValue),\(mode.id),\(sample.size)"
                    do {
                        let request = try claude.request(system: prompts.system(for: mode, protected: false), message: sample.text)
                        let start = Date()
                        let (data, response) = try await URLSession.shared.data(for: request)
                        let seconds = Date().timeIntervalSince(start)
                        let answer = try Claude.parse(status: (response as? HTTPURLResponse)?.statusCode ?? 0, data: data)
                        let usage = (try JSONSerialization.jsonObject(with: data) as? [String: Any])?["usage"] as? [String: Any]
                        let input = usage?["input_tokens"] as? Int ?? 0, output = usage?["output_tokens"] as? Int ?? 0
                        let dollars = cost(setup.model, Double(input), Double(output))
                        total += dollars
                        print("\(label),\(String(format: "%.2f", seconds)),\(input),\(output),\(String(format: "%.6f", dollars)),\(String(format: "%.2f", Double(answer.count) / Double(sample.text.count)))")
                    } catch {
                        print("\(label),failed: \(error.localizedDescription)")
                    }
                    fflush(stdout)
                }
            }
        }
        print("This run cost about \(money(total)).")
    }

    static func cost(_ model: String, _ input: Double, _ output: Double) -> Double {
        let price = prices[model] ?? (0, 0)
        return (input * price.0 + output * price.1) / 1_000_000
    }

    private static func money(_ dollars: Double) -> String { String(format: "$%.3f", dollars) }
}
