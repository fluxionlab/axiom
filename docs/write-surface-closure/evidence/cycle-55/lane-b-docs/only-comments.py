"""Says whether two states of src/ differ in comments only. Run in the root of the repository.

    python3 only-comments.py <old commit> [<new commit>]      (without it: the working tree)

Every file under src/ is compared. A .mbt file is compared with its comments
taken out: a line that holds nothing but a comment is dropped, a comment after
code is cut off with the blanks before it. Everything else, blank lines
included, has to be the same character by character, and so has every file that
is not .mbt. `//` in a string, in a character or in a line of a multi-line
string (`#|`, `$|`) is no comment. Exit code 1 when anything else differs.
"""
import difflib, os, subprocess, sys


def git(*a):
    return subprocess.run(["git", *a], check=True, capture_output=True).stdout


def state(commit):
    if commit:
        names = git("ls-tree", "-r", "-z", "--name-only", commit, "src").split(b"\0")
        return {n.decode(): git("show", f"{commit}:{n.decode()}") for n in names if n}
    names = git("ls-files", "-z", "-co", "--exclude-standard", "src").split(b"\0")
    # A link counts by where it points, as in a commit
    return {n.decode(): os.readlink(n) if os.path.islink(n) else open(n, "rb").read()
            for n in names if n and os.path.lexists(n)}


def comment_at(line):
    """Where the comment of a line starts, or -1."""
    if line.lstrip().startswith(("#|", "$|")):
        return -1
    i, quote = 0, None
    while i < len(line):
        c = line[i]
        if quote:
            if c == "\\":
                i += 1
            elif c == quote:
                quote = None
        elif c == '"':
            quote = c
        elif c == "'":
            end = line.find("'", i + (3 if line[i + 1:i + 2] == "\\" else 2))
            if 0 < end <= i + 12:
                i = end
        elif c == "/" and line[i:i + 2] == "//":
            return i
        i += 1
    return -1


def without_comments(data):
    out, n = [], 0
    for line in data.decode().split("\n"):
        at = comment_at(line)
        if at < 0:
            out.append(line)
            continue
        n += 1
        if line[:at].strip():
            out.append(line[:at].rstrip())
    return out, n


old, new = state(sys.argv[1]), state(sys.argv[2] if len(sys.argv) > 2 else None)
bad, touched, comments = 0, [], 0
for name in sorted(old.keys() | new.keys()):
    if name not in old or name not in new:
        print("only in one state:", name)
        bad += 1
        continue
    if name.endswith(".mbt"):
        (a, _), (b, n) = without_comments(old[name]), without_comments(new[name])
        comments += n
    else:
        a, b = old[name], new[name]
    if a != b:
        bad += 1
        print("differs beyond comments:", name)
        if name.endswith(".mbt"):
            print("\n".join(difflib.unified_diff(a, b, lineterm="", n=0)))
    elif old[name] != new[name]:
        touched.append(name)
print(f"{len(new)} files compared, {comments} comment lines taken out; "
      f"{len(touched)} differ in comments only, {bad} beyond comments")
for t in touched:
    print("  comments only:", t)
sys.exit(1 if bad else 0)
