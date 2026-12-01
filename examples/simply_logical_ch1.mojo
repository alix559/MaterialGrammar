"""Simply Logical Chapter 1.0 (London Underground) running in Mojo via TreallaEngine."""

from trealla import TreallaEngine


def main() raises:
    var engine = TreallaEngine()
    engine.consult("prolog/examples/london_underground.pl")

    print("=== 1. Direct Connections from Bond Street ===")
    print(engine.query_all("connected(bond_street, Station, Line)"))

    print("\n=== 2. Two-Hop Same-Line Connections ===")
    for sol in engine.query_iter("connected(X, Y, L), connected(Y, Z, L)"):
        print(" ", sol)

    print("\n=== 3. Nearby Stations from Tottenham Court Road ===")
    print(engine.query_all("nearby(tottenham_court_road, W)"))
    print(
        "Is bond_street nearby charing_cross?",
        engine.eval("nearby(bond_street, charing_cross)"),
    )

    print("\n=== 4. Exercise 1.1: not_too_far (Line Changes Allowed) ===")
    # bond_street -> oxford_circus (central) -> piccadilly_circus (bakerloo)
    print(
        "not_too_far(bond_street, piccadilly_circus):",
        engine.eval("not_too_far(bond_street, piccadilly_circus)"),
    )
    print(
        "All stations not_too_far from bond_street:",
        engine.query_all("not_too_far(bond_street, Dest)"),
    )

    print("\n=== 5. Bonus: Symmetric Connections via SLG Tabling (Terminates!) ===")
    print("Central line both ways:", engine.query_all("bi_connected(X, Y, central)"))
    print(
        "Direct bond_street <-> charing_cross (false, terminates cleanly):",
        engine.eval("bi_connected(bond_street, charing_cross, _L)"),
    )
