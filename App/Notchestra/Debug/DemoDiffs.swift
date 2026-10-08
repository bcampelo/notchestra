#if DEBUG
import Foundation
import NotchestraCore

/// Debug only: diffs of the demo runs, whose project folders do not exist. The changed files panel
/// takes its +/- counts from here, so the panel and the diff agree.
enum DemoDiffs {
    nonisolated static func diff(record: RunRecord, round: Int?, path: String) async -> RunChanges.DiffResult {
        if record.runId == "20261004-201544-77d2" { return .notStarted }
        if path.hasSuffix(".png") {
            return .diff(FileDiff.parse("Binary files /dev/null and b/\(path) differ\n", path: path))
        }
        if let text = text(runId: record.runId, round: round, path: path) {
            return .diff(FileDiff.parse(text, path: path))
        }
        let files: [ChangedFile]
        switch await DemoFixtures.changes(record: record, round: round) {
        case .files(let list): files = list
        case .noCommit(let round): return .noCommit(round: round)
        default: files = []
        }
        guard let file = files.first(where: { $0.path == path }) else {
            return .diff(FileDiff(path: path, isBinary: false, hunks: []))
        }
        return .diff(FileDiff.parse(generic(file), path: path))
    }

    /// Hand-written diffs for the screens in the snapshots.
    nonisolated static func text(runId: String, round: Int?, path: String) -> String? {
        switch (runId, round, path) {
        case ("20261007-180033-1109", nil, "fizzbuzz.py"): fizzbuzzFinal
        case ("20261007-180033-1109", 1, "fizzbuzz.py"): fizzbuzzFirst
        case ("20261007-180033-1109", 2, "fizzbuzz.py"): fizzbuzzFix
        case ("20261007-180033-1109", nil, "test_fizzbuzz.py"), ("20261007-180033-1109", 1, "test_fizzbuzz.py"): fizzbuzzTests
        case (DemoFixtures.liveRunId, _, "src/signup/validate.ts") where round != 2: validate
        default: nil
        }
    }

    /// Counts for the panel, from the hand-written diff when there is one.
    nonisolated static func counts(runId: String, round: Int?, path: String) -> (Int, Int)? {
        guard let text = text(runId: runId, round: round, path: path) else { return nil }
        let diff = FileDiff.parse(text, path: path)
        return (diff.additions, diff.deletions)
    }

    /// Placeholder lines for the other demo files.
    private nonisolated static func generic(_ file: ChangedFile) -> String {
        let added = file.additions ?? 0
        let removed = file.deletions ?? 0
        var lines = ["@@ -1,\(removed + 1) +1,\(added + 1) @@", " // \((file.path as NSString).lastPathComponent)"]
        lines += (0..<removed).map { "-// previous line \($0 + 1)" }
        lines += (0..<added).map { "+// new line \($0 + 1)" }
        return lines.joined(separator: "\n") + "\n"
    }

    private static let fizzbuzzBody = """
    \"\"\"FizzBuzz from 1 to 30.\"\"\"


    def fizzbuzz(n: int) -> str:
        if n % 15 == 0:
            return "FizzBuzz"
        if n % 3 == 0:
            return "Fizz"
        if n % 5 == 0:
            return "Buzz"
        return str(n)


    def main() -> None:
        for n in range(1, 31):
            print(fizzbuzz(n))


    if __name__ == "__main__":
        main()
    """

    private static var fizzbuzzFinal: String {
        let lines = fizzbuzzBody.split(separator: "\n", omittingEmptySubsequences: false)
        return "@@ -0,0 +1,\(lines.count) @@\n" + lines.map { "+\($0)" }.joined(separator: "\n") + "\n"
    }

    private static let fizzbuzzFirst = """
    @@ -0,0 +1,20 @@
    +\"\"\"FizzBuzz from 1 to 30.\"\"\"
    +
    +
    +def fizzbuzz(n):
    +    if n % 3 == 0:
    +        return "Fizz"
    +    if n % 5 == 0:
    +        return "Buzz"
    +    if n % 15 == 0:
    +        return "FizzBuzz"
    +    return str(n)
    +
    +
    +def main() -> None:
    +    for n in range(1, 31):
    +        print(fizzbuzz(n))
    +
    +
    +if __name__ == "__main__":
    +    main()

    """

    private static let fizzbuzzFix = """
    @@ -1,12 +1,12 @@
     \"\"\"FizzBuzz from 1 to 30.\"\"\"
     
     
    -def fizzbuzz(n):
    +def fizzbuzz(n: int) -> str:
    +    if n % 15 == 0:
    +        return "FizzBuzz"
         if n % 3 == 0:
             return "Fizz"
         if n % 5 == 0:
             return "Buzz"
    -    if n % 15 == 0:
    -        return "FizzBuzz"
         return str(n)
     
     

    """

    private static let fizzbuzzTests = """
    @@ -0,0 +1,23 @@
    +import unittest
    +
    +from fizzbuzz import fizzbuzz
    +
    +
    +class TestFizzBuzz(unittest.TestCase):
    +    def test_fizz(self):
    +        self.assertEqual(fizzbuzz(3), "Fizz")
    +        self.assertEqual(fizzbuzz(9), "Fizz")
    +
    +    def test_buzz(self):
    +        self.assertEqual(fizzbuzz(5), "Buzz")
    +        self.assertEqual(fizzbuzz(20), "Buzz")
    +
    +    def test_fizzbuzz(self):
    +        self.assertEqual(fizzbuzz(15), "FizzBuzz")
    +        self.assertEqual(fizzbuzz(30), "FizzBuzz")
    +
    +    def test_number(self):
    +        self.assertEqual(fizzbuzz(7), "7")
    +
    +
    +if __name__ == "__main__":
    +    unittest.main()

    """

    private static let validate = """
    diff --git a/src/signup/validate.ts b/src/signup/validate.ts
    index 4be1c2a..9f03d7e 100644
    --- a/src/signup/validate.ts
    +++ b/src/signup/validate.ts
    @@ -1,12 +1,27 @@
     import type { SignupForm } from "./types";
     
    -export function validate(form: SignupForm): boolean {
    -  return form.email.length > 0 && form.password.length > 0;
    +export type SignupErrors = Partial<Record<keyof SignupForm, string>>;
    +
    +const EMAIL = /^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/;
    +export const MIN_PASSWORD = 8;
    +
    +export function validate(form: SignupForm): SignupErrors {
    +  const errors: SignupErrors = {};
    +  if (form.email.length === 0) {
    +    errors.email = "Informe o e-mail.";
    +  } else if (!EMAIL.test(form.email)) {
    +    errors.email = "E-mail inválido.";
    +  }
    +  if (form.password.length < MIN_PASSWORD) {
    +    errors.password = `A senha precisa de ${MIN_PASSWORD} caracteres.`;
    +  }
    +  return errors;
     }
     
     export function normalize(form: SignupForm): SignupForm {
       return {
         ...form,
         name: form.name.trim(),
    @@ -40,9 +55,13 @@ export function toPayload(form: SignupForm) {
       return {
         email: form.email,
         password: form.password,
    -    newsletter: form.newsletter ?? false,
    +    newsletter: Boolean(form.newsletter),
       };
     }
    +
    +export function isValid(form: SignupForm): boolean {
    +  return Object.keys(validate(form)).length === 0;
    +}
     
     export const SIGNUP_FIELDS = ["name", "email", "password"] as const;
    \\ No newline at end of file

    """
}
#endif
