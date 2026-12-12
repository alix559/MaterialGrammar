# MaterialGrammar

Trealla Prolog embedded through a Mojo wrapper, with a Python API and Jupyter cell magics (`%prolog` / `%%prolog`).

Supported platforms: **macOS Apple Silicon** (`osx-arm64`) and **Linux x86_64** (`linux-64`).

## Download

```bash
git clone https://github.com/alix559/MaterialGrammar.git
cd MaterialGrammar
```

Trealla itself is not in this repository. The first native build clones [trealla-prolog/trealla](https://github.com/trealla-prolog/trealla) into `vendor/trealla` and compiles it.

## Installation

You need:

- Git
- Make and a C compiler (`clang` or `gcc`). On macOS, install the Xcode Command Line Tools with `xcode-select --install`. On Debian or Ubuntu, `sudo apt install build-essential`.
- [Pixi](https://pixi.sh), which installs Mojo 1.2+ and Python:

```bash
curl -fsSL https://pixi.sh/install.sh | sh
```

Open a new shell so `pixi` is on your `PATH`, then from the repository root:

```bash
pixi install
pixi run install-py
```

`pixi run install-py` builds `libtrealla`, compiles the Mojo extension, and installs the `material_grammar` package into the Pixi environment. The first run needs network access so it can clone and compile Trealla.

Check that the build works:

```bash
pixi run smoke
pixi run test
pixi run test-py
```

### Install without Pixi

If Mojo 1.2 or newer is already on your `PATH` (or `MOJO_BIN` points at it) and you have Python 3.10+:

```bash
make -C c_shim
pip install --no-build-isolation --no-deps -e ".[jupyter]"
```

Run these from the repository root. `pip install` calls the same native build as `pixi run install-py`.

## Using it

Commands below assume the Pixi environment. Prefix them with `pixi run` as shown, or run `pixi shell` once and then call `python`, `jupyter`, and `mojo` directly.

### Python

```python
import material_grammar as mg

mg.consult("prolog/examples/london_underground.pl")
print(mg.query("connected(bond_street, Station, Line)"))
print(mg.query_once("X is 2 + 2"))  # {'X': 4}
```

Other calls on the same background engine:

| Call | What it does |
| --- | --- |
| `mg.consult_text("parent(tom, bob).")` | Load clauses from a string |
| `mg.use_module("clpz")` | Import a Trealla library |
| `mg.eval("nearby(bond_street, oxford_circus)")` | `True` if the goal succeeds |
| `mg.query("nat(X)", limit=5)` | At most five solutions (safe for infinite generators) |
| `mg.query_iter("connected(X, Y, L)")` | Stream solutions one at a time |
| `mg.reset()` | Drop the background engine and start a new one |

`mg.query` returns a list of binding dicts. In Jupyter that list renders as an HTML table. For a private engine instead of the shared one:

```python
with mg.PrologEngine() as eng:
    eng.consult("prolog/examples/knowledge.pl")
    print(eng.query_all("reachable(a, Target)"))
```

### Jupyter

```bash
pixi run lab
```

That opens `examples/london_underground.ipynb`. `pixi run notebook` starts Jupyter Lab without opening a specific file.

Importing the package registers the magics. You can also load them explicitly:

```python
%load_ext material_grammar
```

Define clauses and run queries in one cell. A line that starts with `?-` is a query; everything else is consulted.

```prolog
%%prolog --reset
parent(tom, bob).
parent(bob, ann).
grandparent(X, Z) :- parent(X, Y), parent(Y, Z).

?- grandparent(tom, Who).
```

Line-magic examples:

```prolog
%prolog -f prolog/examples/london_underground.pl
%prolog connected(bond_street, Station, Line)
%prolog -n 5 -o routes connected(bond_street, Station, Line)
```

`-o routes` stores the result in the Python name `routes`. Useful flags:

| Flag | Meaning |
| --- | --- |
| `-r`, `--reset` | Start a fresh Prolog engine before the cell |
| `-f`, `--file` PATH | Consult a `.pl` file |
| `-n`, `--limit` N | Stop after N solutions |
| `-o`, `--out` NAME | Bind the result to a Python variable |
| `-i`, `--input` EXPR | Pass a Python value in as the Prolog `Input` term |
| `-q`, `--query` | Treat the whole cell body as one query |
| `--quiet` | Suppress the "loaded clauses" status line |

### Mojo

Run the bundled demos from the repository root (the engine looks for `prolog/bridge.pl` and `build/libtrealla` relative to the working directory):

```bash
pixi run examples       # examples/demo.mojo
pixi run underground    # examples/simply_logical_ch1.mojo
```

A short program of your own:

```mojo
from trealla import TreallaEngine

def main() raises:
    var engine = TreallaEngine()
    engine.consult("prolog/examples/london_underground.pl")
    print(engine.query_all("connected(bond_street, Station, Line)"))
```

```bash
pixi run mojo run --Werror -I src your_program.mojo
```
