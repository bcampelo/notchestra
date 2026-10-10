import Foundation

/// The demo repository the first use assistant offers: a small Python project in
/// `~/Notchestra-demo` with a README and tests (standard library `unittest`, no install needed),
/// committed so an orchestra can start from it, and a request ready to plan.
public enum DemoProject {
    public enum Outcome: Sendable, Equatable {
        case created
        /// The folder already has the demo (it has the marker file): reused as it is.
        case alreadyThere
    }

    public enum CreateError: Error, Sendable, Equatable {
        /// The folder exists, is not empty and is not the demo: nothing is touched.
        case folderInUse(path: String)
        case failed(String)
    }

    public static var defaultURL: URL {
        URL(fileURLWithPath: NSHomeDirectory(), isDirectory: true).appendingPathComponent("Notchestra-demo", isDirectory: true)
    }

    /// Marks the folder as the demo, so opening the assistant again reuses it.
    public static let markerFile = ".notchestra-demo"

    /// The request of the example orchestra (three tasks that can run side by side, then a review).
    public static let request = """
    Adicione prioridade às tarefas (alta, média ou baixa, padrão média), faça a listagem mostrar \
    as de prioridade alta primeiro e permita filtrar por prioridade na linha de comando. Escreva \
    os testes de cada parte e atualize o README com exemplos de uso.
    """

    /// Relative path and content of every file of the demo.
    public static let files: [(path: String, content: String)] = [
        (markerFile, "Projeto de demonstração criado pelo Notchestra. Pode apagar a pasta quando quiser.\n"),
        (".gitignore", "__pycache__/\n*.pyc\n.venv/\n"),
        ("README.md", """
        # Tarefas

        Uma lista de tarefas pequena em Python, usada como demonstração do Notchestra.

        ## Uso

        ```bash
        python3 tasks.py add "Comprar café"
        python3 tasks.py list
        python3 tasks.py done 1
        ```

        As tarefas ficam em `tasks.json`, na pasta atual.

        ## Testes

        ```bash
        python3 -m unittest
        ```

        """),
        ("tasks.py", """
        \"\"\"A tiny to-do list kept in a JSON file.\"\"\"

        import json
        import sys
        from dataclasses import asdict, dataclass
        from pathlib import Path

        STORE = Path("tasks.json")


        @dataclass
        class Task:
            id: int
            title: str
            done: bool = False


        def load(path=STORE):
            if not path.exists():
                return []
            return [Task(**item) for item in json.loads(path.read_text())]


        def save(tasks, path=STORE):
            path.write_text(json.dumps([asdict(task) for task in tasks], indent=2))


        def add(tasks, title):
            title = title.strip()
            if not title:
                raise ValueError("title is empty")
            task = Task(id=max((t.id for t in tasks), default=0) + 1, title=title)
            tasks.append(task)
            return task


        def complete(tasks, task_id):
            for task in tasks:
                if task.id == task_id:
                    task.done = True
                    return task
            raise KeyError(task_id)


        def pending(tasks):
            return [task for task in tasks if not task.done]


        def format_task(task):
            mark = "x" if task.done else " "
            return f"[{mark}] {task.id}. {task.title}"


        def main(argv):
            tasks = load()
            if len(argv) >= 2 and argv[0] == "add":
                task = add(tasks, " ".join(argv[1:]))
                save(tasks)
                print(format_task(task))
            elif len(argv) == 2 and argv[0] == "done":
                print(format_task(complete(tasks, int(argv[1]))))
                save(tasks)
            elif argv == ["list"] or not argv:
                for task in tasks:
                    print(format_task(task))
            else:
                print("usage: tasks.py add <title> | done <id> | list", file=sys.stderr)
                return 2
            return 0


        if __name__ == "__main__":
            sys.exit(main(sys.argv[1:]))

        """),
        ("test_tasks.py", """
        import tempfile
        import unittest
        from pathlib import Path

        import tasks


        class TasksTest(unittest.TestCase):
            def test_add_numbers_tasks(self):
                items = []
                tasks.add(items, "Comprar café")
                second = tasks.add(items, "Ler")
                self.assertEqual(second.id, 2)

            def test_add_refuses_an_empty_title(self):
                with self.assertRaises(ValueError):
                    tasks.add([], "   ")

            def test_complete_and_pending(self):
                items = []
                tasks.add(items, "A")
                tasks.add(items, "B")
                tasks.complete(items, 1)
                self.assertEqual([t.title for t in tasks.pending(items)], ["B"])

            def test_save_and_load(self):
                with tempfile.TemporaryDirectory() as folder:
                    path = Path(folder) / "tasks.json"
                    items = []
                    tasks.add(items, "A")
                    tasks.save(items, path)
                    self.assertEqual(tasks.load(path), items)


        if __name__ == "__main__":
            unittest.main()

        """),
    ]

    /// Creates the demo in `url` (`~/Notchestra-demo` by default): the files, `git init` and one
    /// commit. A folder that already has the marker is reused; any other non-empty folder is
    /// refused and left as it is.
    public static func create(at url: URL = defaultURL, runner: AgentRunner = AgentRunner()) async throws(CreateError) -> Outcome {
        let fm = FileManager.default
        if fm.fileExists(atPath: url.appendingPathComponent(markerFile).path) { return .alreadyThere }
        let existing = (try? fm.contentsOfDirectory(atPath: url.path)) ?? []
        guard existing.filter({ $0 != ".DS_Store" }).isEmpty else { throw .folderInUse(path: url.path) }
        do {
            try fm.createDirectory(at: url, withIntermediateDirectories: true)
            for file in files {
                let target = url.appendingPathComponent(file.path)
                try Data(file.content.utf8).write(to: target, options: .atomic)
            }
        } catch {
            throw .failed(error.localizedDescription)
        }
        let git = Git(runner: runner, directory: url)
        do {
            try await git.run(["init", "-q", "-b", "main"])
            try await git.run(["add", "-A"])
            // A Mac without a git identity still gets its first commit.
            try await git.run([
                "-c", "user.name=Notchestra", "-c", "user.email=demo@notchestra.local", "-c", "commit.gpgsign=false",
                "commit", "-q", "-m", "Initial commit",
            ])
        } catch let error as ReviewLoopError {
            throw .failed(error.description)
        } catch {
            throw .failed(String(describing: error))
        }
        return .created
    }
}
