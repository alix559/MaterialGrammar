"""End-to-end demonstration of TreallaEngine symbolic reasoning in Mojo."""

from trealla import TreallaEngine


def main() raises:
    var engine = TreallaEngine()

    print("=== 1. Consulting Knowledge Base, Tabling & DCG ASTs ===")
    engine.consult("prolog/examples/knowledge.pl")

    var reachable = engine.query_all("reachable(a, Target)")
    print("Cyclic graph reachable(a, Target):", reachable)

    var ast_json = engine.query_all('parse_expr("(10+20)*3", AST)')
    print('DCG AST for "(10+20)*3":', ast_json)

    print("\n=== 2. CLP(Z) Finite-Domain Constraint Solving ===")
    engine.use_module("clpz")
    var clpz_sol = engine.query_all(
        "A in 1..9, B in 1..9, C in 1..9, A #< B, B #< C, A + B + C #= 15, A * B * C #= 80, label([A, B, C])"
    )
    print("CLP(Z) solution:", clpz_sol)

    print("\n=== 3. Lazy Backtracking Stream (query_iter) ===")
    var count = 0
    for sol in engine.query_iter(
        "X in 1..100, Y in 1..100, X #< Y, X*X + Y*Y #= 25*25, label([X, Y])"
    ):
        count += 1
        print(t"  Pythagorean triple #{count}: {sol}")

    print("\n=== 4. Injection-Safe JSON Payload Input ===")
    var json_payload = String(
        '{"rule_author":"Ada \\"Lovelace\\"; halt.","weights":[3,5,8,13]}'
    )
    var filtered = engine.query_all_with_json(
        "json_get(Input, rule_author, Author), json_get(Input, weights, Ws), member(W, Ws), W mod 2 =:= 1",
        json_payload,
    )
    print("Filtered odd weights from JSON:", filtered)
