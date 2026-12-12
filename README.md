# MaterialGrammar

Trealla Prolog for Python and Jupyter (`%prolog` / `%%prolog`).

## Download

```bash
git clone https://github.com/alix559/MaterialGrammar.git
cd MaterialGrammar
```

## Install

```bash
./install.sh
```

That downloads Mojo and Jupyter, builds Trealla, installs the Python package, and registers a Jupyter kernel named **Material Grammar**.

## Use

Open Jupyter and select the **Material Grammar** kernel. Importing the package turns on the Prolog magic:

```python
import material_grammar
```

```prolog
%%prolog
parent(tom, bob).
parent(bob, ann).
grandparent(X, Z) :- parent(X, Y), parent(Y, Z).

?- grandparent(tom, Who).
```

Or load a file from Python:

```python
import material_grammar as mg

mg.consult("prolog/examples/london_underground.pl")
mg.query("connected(bond_street, Station, Line)")
```

`pixi run lab` opens `examples/london_underground.ipynb` on this kernel.
