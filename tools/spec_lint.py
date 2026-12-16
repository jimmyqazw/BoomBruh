#!/usr/bin/env python3
"""Check the project's governance files without reading archived documents."""

from dataclasses import dataclass, field
from datetime import date
from graphlib import CycleError, TopologicalSorter
from itertools import combinations
import json
from pathlib import Path
import posixpath
import re


TASK_ID = re.compile(r"T-(?!000)[0-9]{3}[a-z]*")
CLAIMANT = re.compile(r"[^/\s]+/[^/\s]+ / \S.*")
STATUSES = {"TODO", "IN_PROGRESS", "DONE", "BLOCKED"}
REVIEW_LEVELS = {"R1", "R2", "R3", "M-GATE"}
MILESTONES = set(range(10))
LAYER_NUMBERS = set(range(1, 9))
HEADING = re.compile(r"^(#{1,6})[ \t]+(.+)")
FENCE = re.compile(r"^ {0,3}(`{3,}|~{3,})(.*)$")


@dataclass
class Result:
    errors: list[str] = field(default_factory=list)
    warnings: list[str] = field(default_factory=list)
    details: list[str] = field(default_factory=list)
    skipped: str = ""

    def error(self, message):
        self.errors.append(message)

    def read(self, root, filename):
        try:
            return (root / filename).read_text(encoding="utf-8")
        except (OSError, UnicodeError) as exc:
            self.error(f"{filename} 讀取失敗（{exc}）")
            return ""


@dataclass
class Task:
    identifier: str
    status: str
    review: str
    dependencies: list[str]
    scope: str
    acceptance: str
    line: int

    @property
    def location(self):
        return f"gaps.md:{self.line} {self.identifier}"


def markdown_lines(text):
    """Yield source line numbers and content, excluding fenced code blocks."""
    opening = ""
    for number, line in enumerate(text.splitlines(), 1):
        fence = FENCE.match(line)
        if opening:
            if fence and fence[1].startswith(opening) and not fence[2].strip():
                opening = ""
        elif fence:
            opening = fence[1]
        else:
            yield number, line.strip()


def section(lines, prefix):
    level = 0
    for number, line in lines:
        heading = HEADING.match(line)
        if level:
            if heading and len(heading[1]) <= level:
                break
            yield number, line
        elif heading and re.match(prefix, heading[2]):
            level = len(heading[1])


def table_rows(lines):
    for number, line in lines:
        if line.startswith("|"):
            cells = re.split(r"(?<!\\)\|", line[1:])
            if cells[-1] == "":
                cells.pop()
            yield number, [cell.strip() for cell in cells]


def check_file_map(root, agents, result):
    registered = set()
    for number, cells in table_rows(section(markdown_lines(agents), r"2\.2\s")):
        if not cells or cells[0] == "檔案路徑" or re.fullmatch(r":?-+:?", cells[0]):
            continue
        path_text = cells[0].strip("`")
        path = Path(path_text)
        if not path_text or path.is_absolute() or ".." in path.parts:
            result.error(f"AGENTS.md:{number} 檔案地圖路徑無效（{cells[0]}）")
            continue
        registered.add(path)
        target = root / path
        exists = target.is_dir() if path_text.endswith("/") else target.exists()
        if not exists:
            result.error(f"AGENTS.md:{number} 檔案地圖的路徑不存在或類型不符（{path_text}）")
    if not registered:
        result.error("AGENTS.md §2.2 找不到檔案地圖項目")
    docs = root / "docs"
    if docs.is_dir():
        for document in sorted(docs.glob("*.md")):
            relative = document.relative_to(root)
            if document.is_file() and relative not in registered:
                result.error(f"{relative} 未登錄於 AGENTS.md §2.2")


def parse_ids(value, location, result):
    if not value or value in {"-", "(none)"}:
        return []
    valid = []
    for item in re.split(r"[,，、\s]+", value):
        identifier = item.strip("`")
        if TASK_ID.fullmatch(identifier):
            valid.append(identifier)
        elif identifier:
            result.error(f"{location} 任務 ID 不合法（{identifier}）")
    return valid


def parse_board(board, result):
    lines = list(markdown_lines(board))
    raw_lines = board.splitlines()
    indices = []
    for number, line in lines:
        if re.match(r"#{2,6}\s", line):
            break
        index = re.match(r"Archived DONE\s*[:：]\s*(.*)", line)
        if index:
            indices.append((number, index[1]))
    if len(indices) != 1:
        result.error("gaps.md 頂部須有一個 Archived DONE 索引")
    archived = set()
    for number, value in indices:
        for identifier in parse_ids(value, f"gaps.md:{number} Archived DONE", result):
            if identifier in archived:
                result.error(f"gaps.md:{number} 封存 ID 重複（{identifier}）")
            archived.add(identifier)

    tasks = {}
    for number, cells in table_rows(lines):
        # Editors realign Markdown tables on save, so column padding is ignored.
        if not raw_lines[number - 1].rstrip().endswith("|"):
            result.error(f"gaps.md:{number} 表格列須以 | 結尾")
        if not cells or not cells[0].strip("`").startswith("T-"):
            continue
        identifier = cells[0].strip("`")
        location = f"gaps.md:{number} {identifier}"
        if not TASK_ID.fullmatch(identifier) or len(cells) != 8:
            result.error(f"{location} 任務 ID 或欄數不合法")
            continue
        if identifier in tasks:
            result.error(f"{location} 活躍任務 ID 重複")
            continue
        status = cells[2].strip("`")
        review = cells[3].strip("`")
        dependencies = parse_ids(cells[4], f"{location} Depends On", result)
        tasks[identifier] = Task(identifier, status, review, dependencies, cells[5], cells[7], number)
        if identifier in archived:
            result.error(f"{location} 同時出現在活躍看板與 Archived DONE")
        if status not in STATUSES:
            result.error(f"{location} 狀態不合法（{status}）")
        if status == "IN_PROGRESS" and not CLAIMANT.fullmatch(cells[6]):
            result.error(f"{location} 認領者須填寫「人名/AgentID / 時間」")
    if not tasks and not archived:
        result.error("gaps.md 找不到活躍或封存任務")
    return tasks, archived


def check_dependencies(tasks, archived, result):
    graph = {}
    for task in tasks.values():
        graph[task.identifier] = []
        for dependency in task.dependencies:
            if dependency in tasks:
                graph[task.identifier].append(dependency)
                if task.status in {"IN_PROGRESS", "DONE"} and tasks[dependency].status != "DONE":
                    result.error(f"{task.location} 為 {task.status}，但前置任務 {dependency} 尚未 DONE")
            elif dependency not in archived:
                result.error(f"{task.location} 找不到前置任務 {dependency}")
    try:
        list(TopologicalSorter(graph).static_order())
    except CycleError as exc:
        result.error(f"gaps.md 循環依賴（Cycle）{' → '.join(exc.args[1])}")


def lock_paths(task, result):
    if task.scope == "全專案" or task.scope.startswith(("全專案（", "全專案 +")):
        return ["."]
    paths = []
    for entry in re.split(r"[,，、]", task.scope):
        path = entry.strip().strip("`")
        normalized = posixpath.normpath(path)
        if path in {"", "-"} or path.startswith("/") or normalized == ".." or normalized.startswith("../"):
            result.error(f"{task.location} Lock Scope 路徑不合法（{entry.strip()}）")
        else:
            paths.append(normalized)
    return paths


def patterns_overlap(left, right):
    """Check whether two path components using '*' or '?' share a match."""
    if not any(wildcard in left or wildcard in right for wildcard in "*?"):
        return left == right
    pending = [(0, 0)]
    visited = set()
    while pending:
        i, j = pending.pop()
        if (i, j) in visited:
            continue
        visited.add((i, j))
        if i == len(left) and j == len(right):
            return True
        a = left[i] if i < len(left) else ""
        b = right[j] if j < len(right) else ""
        if a == "*":
            pending.append((i + 1, j))
        if b == "*":
            pending.append((i, j + 1))
        if a and b and (a == b or a in "*?" or b in "*?"):
            pending.append((i + (a != "*"), j + (b != "*")))
    return False


def paths_overlap(left, right):
    if left == "." or right == ".":
        return True
    return all(patterns_overlap(a, b) for a, b in zip(left.split("/"), right.split("/")))


def check_locks(tasks, result):
    active = [task for task in tasks.values() if task.status == "IN_PROGRESS"]
    gates = [task.identifier for task in active if task.review == "M-GATE"]
    if gates and len(active) > 1:
        active_ids = ", ".join(task.identifier for task in active)
        result.error(f"gaps.md M-GATE 獨佔屏障衝突（{', '.join(gates)}）。認領中任務 {active_ids}")
    scopes = [(task, lock_paths(task, result)) for task in active]
    for (first, first_paths), (second, second_paths) in combinations(scopes, 2):
        for left in first_paths:
            for right in second_paths:
                if paths_overlap(left, right):
                    result.error(f"{first.location} 與 {second.identifier} 的互斥鎖衝突（{left} / {right}）")


def check_cross_document(agents, roadmap, board, design, tasks, result):
    content = "\n".join(line for _, line in markdown_lines(agents))
    coverage = {int(number) for number in re.findall(r"\bM([0-9])\b", content)}
    for start, end in re.findall(r"\bM([0-9])\s*[-–—～]\s*M([0-9])\b", content):
        coverage.update(range(int(start), int(end) + 1))
    milestones = [("AGENTS.md", coverage)]
    for filename, text in (("ROADMAP.md", roadmap), ("gaps.md", board)):
        milestones.append((filename, {
            int(match[1]) for _, line in markdown_lines(text)
            if (match := re.match(r"#{2,3}\s+M([0-9])(?=\s|[:：])", line))
        }))
    for filename, present in milestones:
        if MILESTONES - present:
            missing = ", ".join(f"M{number}" for number in sorted(MILESTONES - present))
            result.error(f"{filename} 缺少里程碑 {missing}")

    sections = set()
    for line_number, line in markdown_lines(design):
        match = re.match(r"##\s+([0-9]+)\.\s+\S", line)
        if not match:
            continue
        number = int(match[1])
        if number in sections:
            result.error(f"docs/DESIGN_ACTIVE.md:{line_number} 章節 §{number} 重複")
        sections.add(number)
    for number in sorted(set(range(1, 6)) - sections):
        result.error(f"docs/DESIGN_ACTIVE.md 缺少 §{number} 標題")
    for task in tasks.values():
        if task.review not in REVIEW_LEVELS:
            result.error(f"{task.location} 審查級別不合法（{task.review}）")
        if "DESIGN_ACTIVE.md" in task.scope or "DESIGN_ACTIVE.md" in task.acceptance:
            for value in re.findall(r"§\s*([0-9]+)", task.acceptance):
                if int(value) not in sections:
                    result.error(f"{task.location} 引用不存在的 docs/DESIGN_ACTIVE.md §{value}")


def check_collision_layers(root, result):
    project = root / "project.godot"
    if not project.exists():
        result.skipped = "尚無 project.godot"
        return
    contract = result.read(root, "docs/ARCHITECTURE_CORE.md")
    expected = {}
    for number, cells in table_rows(section(markdown_lines(contract), r"2\.\s")):
        if not cells or not cells[0].isdigit():
            continue
        layer = int(cells[0])
        if layer not in LAYER_NUMBERS:
            continue
        name = cells[1].strip("`") if len(cells) > 1 else ""
        if not name or layer in expected:
            result.error(f"docs/ARCHITECTURE_CORE.md:{number} 碰撞層 {layer} 名稱缺漏或重複定義")
        else:
            expected[layer] = name
    for layer in sorted(LAYER_NUMBERS - expected.keys()):
        result.error(f"docs/ARCHITECTURE_CORE.md §2 缺少碰撞層 {layer}")

    actual = {}
    in_layer_names = False
    for number, line in enumerate(result.read(root, "project.godot").splitlines(), 1):
        header = re.fullmatch(r"\s*\[([^\]]+)\]\s*(?:;.*)?", line)
        if header:
            in_layer_names = header[1] == "layer_names"
        entry = re.match(r"\s*3d_physics/layer_([1-8])\s*=\s*(.*)", line)
        if not in_layer_names or not entry:
            continue
        layer = int(entry[1])
        value = re.fullmatch(r'"([^"]*)"\s*(?:;.*)?', entry[2])
        if layer in actual:
            result.error(f"project.godot:{number} 碰撞層 {layer} 重複定義")
        actual[layer] = value[1] if value else None
        if not value:
            result.error(f"project.godot:{number} 碰撞層 {layer} 必須是雙引號字串")
    for layer in sorted(LAYER_NUMBERS):
        if layer not in actual:
            result.error(f"project.godot [layer_names] 缺少 3d_physics/layer_{layer}")
        elif layer in expected and actual[layer] is not None and actual[layer] != expected[layer]:
            result.error(f"project.godot 碰撞層 {layer} 為 {actual[layer]!r}，規範要求 {expected[layer]!r}")


def check_task_logs(root, result):
    logs = {}
    for path in sorted((root / "docs/devlog").glob("*.md")):
        task_date, separator, identifier = path.stem.partition("_")
        location = path.relative_to(root)
        if (not path.is_file() or not separator or not TASK_ID.fullmatch(identifier)
                or not re.fullmatch(r"[0-9]{4}-[0-9]{2}-[0-9]{2}", task_date)):
            result.error(f"{location} 日誌檔名須為 YYYY-MM-DD_T-xxx.md")
            continue
        try:
            date.fromisoformat(task_date)
        except ValueError:
            result.error(f"{location} 日誌日期不合法")
            continue
        if identifier in logs:
            result.error(f"{location} 與 {logs[identifier]} 重複記錄任務 {identifier}")
            continue
        logs[identifier] = location
    result.details.append(f"docs/devlog/ 逐任務日誌 {len(logs)} 筆")


def check_po_feel(root, result):
    """Values the PO saved in the feel lab must still be what the game uses."""
    path = root / "config/po_feel.json"
    if not path.exists():
        result.skipped = "PO 尚未微調，全部依原版"
        return
    try:
        tuned = json.loads(path.read_text(encoding="utf-8")).get("tuned", {})
        for identifier, entry in tuned.items():
            text = (root / entry["file"]).read_text(encoding="utf-8")
            found = re.search(rf"(?m)^{re.escape(entry['key'])}\s*=\s*([-+0-9.eE]+)\s*$", text)
            if not found or abs(float(found[1]) - float(entry["value"])) > 0.001:
                result.error(f"{entry['file']} 的 {entry['key']} 與 PO 微調值 {entry['value']} 不符，請改回（{identifier}）")
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as exc:
        result.error(f"config/po_feel.json 無法檢查（{exc!r}）")
        return
    result.details.append(f"PO 微調 {len(tuned)} 項，其餘依原版")


def check_token_budget(agents, tasks, result):
    for label, count, limit in (
        ("gaps.md DONE 任務數", sum(task.status == "DONE" for task in tasks.values()), 15),
        ("AGENTS.md 總行數", len(agents.splitlines()), 220),
    ):
        if count > limit:
            result.warnings.append(f"{label}為 {count}，超過上限 {limit}")


def main():
    root = Path(__file__).resolve().parents[1]
    results = [Result() for _ in range(7)]
    file_map, dependencies, locks, cross_document, collision, tokens, po_feel = results
    agents = file_map.read(root, "AGENTS.md")
    board = dependencies.read(root, "gaps.md")
    roadmap = cross_document.read(root, "ROADMAP.md")
    design = cross_document.read(root, "docs/DESIGN_ACTIVE.md")

    check_file_map(root, agents, file_map)
    tasks, archived = parse_board(board, dependencies)
    check_dependencies(tasks, archived, dependencies)
    check_locks(tasks, locks)
    check_cross_document(agents, roadmap, board, design, tasks, cross_document)
    check_collision_layers(root, collision)
    check_task_logs(root, tokens)
    check_token_budget(agents, tasks, tokens)
    check_po_feel(root, po_feel)

    labels = ("檔案地圖同步", "DAG 依賴與狀態", "互斥鎖與 M-GATE", "跨文件一致性",
              "Godot 碰撞層同步", "逐任務日誌與 Token 膨脹預警", "PO 手感微調值")
    for number, (label, result) in enumerate(zip(labels, results), 1):
        status = ("ERROR" if result.errors else "WARNING" if result.warnings else
                  "SKIP" if result.skipped else "PASS")
        print(f"Check {number} {label} — {status}")
        if result.skipped:
            print(f"  SKIP {result.skipped}")
        for message in result.details:
            print(f"  INFO {message}")
        for message in result.errors:
            print(f"  ERROR {message}")
        for message in result.warnings:
            print(f"  WARNING {message}")
    errors = sum(len(result.errors) for result in results)
    warnings = sum(len(result.warnings) for result in results)
    status = int(errors > 0)
    print(f"EXIT {status}（{errors} ERROR / {warnings} WARNING）")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
