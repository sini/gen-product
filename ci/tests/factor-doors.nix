# factor-doors: the boolean, gate-safe half of the factor-spec doors. The refusals
# themselves are pinned BY MESSAGE on `../tests-error.nix` (`factor-doors`), because a success-only
# table cannot tell a named refusal from a misattributed one.
#
# - The default codec's not-a-node is CATCHABLE: `resolveNode` checks `isAttrs entry && entry ? id_hash`
#   structurally so a coordinate without `id_hash` or absent from `nodeData` raises `not-a-node`.
# - The default codec still addresses a real node, with and without a restriction (live controls).
# - Scalar node ids that are not strings keep addressing: the result door refuses only what
#   gen-graph's `nodeKey` refuses (set, list, function, null), so an INTEGER id works, on a factor
#   spec and on a bare accessor-graph. This does not settle which scalars are node ids
#   (a separate ruling); it pins that this door is no narrower than gen-graph's.
{
  lib,
  genProduct,
  graph,
  ...
}:
let
  fx = import ./_fixtures/graphs.nix { inherit lib graph; };
  inherit (fx)
    defaultFactor
    registryFactor
    hosts
    users
    ;
  gp = genProduct;

  pDefault = gp.productN "cartesian" [
    (defaultFactor "host" hosts)
    (defaultFactor "user" users)
  ];
  good = {
    host = hosts.H_axon01;
    user = users.U_sini;
  };
  ghost = {
    id_hash = "ghost";
    name = "ghost";
  };

  # Integer node ids under an explicit, total codec.
  ints = [
    {
      n = 0;
      name = "zero";
    }
    {
      n = 1;
      name = "one";
    }
  ];
  intFactor = {
    dim = "host";
    graph = {
      nodes = [
        0
        1
      ];
      edges = _: [ ];
      parent = _: null;
      nodeData = i: builtins.elemAt ints i;
    };
    key = e: e.n;
    # Returns `null` when out of range (changed from `throw "not a node"` because `resolveNode`
    # signals absence by value rather than catching throws).
    entryOf = i: if builtins.isInt i && i >= 0 && i < 2 then builtins.elemAt ints i else null;
  };
  pInt = gp.productN "cartesian" [
    intFactor
    (registryFactor "user" users)
  ];

  # Integer/string node ids with explicit `{ dim; graph; key; entryOf; }` identity codec.
  explicitIdFactor = dim: nodes: {
    inherit dim;
    graph = {
      inherit nodes;
      edges = _: [ ];
      parent = _: null;
      nodeData = _: { };
    };
    key = id: id;
    entryOf = id: id;
  };
  pExplicitId = gp.productN "cartesian" [
    (explicitIdFactor "0" [
      0
      1
    ])
    (explicitIdFactor "1" [
      "a"
      "b"
    ])
  ];
  # Returns `null` when absent (changed from `throw "absent"` because `resolveNode` uses no
  # `tryEval` and treats `null` as absence so real throws propagate unmasked).
  poisonGraph = {
    nodes = throw "POISON_NODES";
    edges = _: [ ];
    parent = _: null;
    nodeData = id: if id == "x" then { id_hash = "x"; } else null;
  };
  pPoisonNodes = gp.productN "cartesian" [
    {
      dim = "p";
      graph = poisonGraph;
      key = id: id;
      entryOf = id: if id == "x" then "x" else null;
    }
  ];
in
{
  flake.tests.factor-doors = {
    test-default-codec-not-a-node-is-catchable = {
      expr =
        !(builtins.tryEval (
          builtins.deepSeq (gp.nodeAt {
            host = ghost;
            user = users.U_sini;
          } pDefault) true
        )).success;
      expected = true;
    };
    test-default-codec-addresses-a-node = {
      expr = gp.nodeAt good pDefault;
      expected = "[\"H_axon01\",\"U_sini\"]";
    };
    test-default-codec-restricted-addresses-a-member = {
      expr = gp.nodeAt good (gp.restrict { cells = [ good ]; } pDefault);
      expected = "[\"H_axon01\",\"U_sini\"]";
    };
    test-int-node-id-addresses = {
      expr = gp.nodeAt {
        host = builtins.elemAt ints 1;
        user = users.U_sini;
      } pInt;
      expected = "[1,\"U_sini\"]";
    };
    test-int-node-id-enumerated = {
      expr = pInt.nodes;
      expected = [
        "[0,\"U_sini\"]"
        "[0,\"U_vic\"]"
        "[1,\"U_sini\"]"
        "[1,\"U_vic\"]"
      ];
    };
    # slice/fiber: a fixed coordinate passes the same not-a-node door as `cell`,
    # so a non-node is a CATCHABLE refusal (named on `../tests-error.nix`, `slice-doors`), never an
    # empty fiber at rc 0. Controls: a real node's fiber and slice, and an integer-id fiber.
    test-fiber-non-node-is-catchable = {
      expr = !(builtins.tryEval (builtins.deepSeq (gp.fiber "host" ghost pDefault).nodes true)).success;
      expected = true;
    };
    test-slice-non-node-is-catchable = {
      expr =
        !(builtins.tryEval (
          builtins.deepSeq
            (gp.slice {
              host = hosts.H_axon01;
              user = ghost;
            } pDefault).nodes
            true
        )).success;
      expected = true;
    };
    test-fiber-real-node = {
      expr = (gp.fiber "host" hosts.H_axon01 pDefault).nodes;
      expected = [
        "[\"U_sini\"]"
        "[\"U_vic\"]"
      ];
    };
    test-slice-real-nodes = {
      expr = (gp.slice good pDefault).nodes;
      expected = [ "[]" ];
    };
    test-int-node-id-fiber = {
      expr = (gp.fiber "host" (builtins.elemAt ints 1) pInt).nodes;
      expected = [
        "[\"U_sini\"]"
        "[\"U_vic\"]"
      ];
    };
    # `entryOf`'s guard reads only the pattern's `kind`: a functor whose
    # `__functionArgs` is not an attrset of booleans is decided by the lambda it applies, and a
    # positional `entryOf` with a 1100-character name is read. Both address the node.
    test-entryof-functor-with-malformed-functionArgs-addresses-a-node = {
      expr = gp.nodeAt good (
        gp.productN "cartesian" [
          (
            registryFactor "host" hosts
            // {
              entryOf = {
                __functor = _: id: hosts.${id};
                __functionArgs = {
                  a = 1;
                };
              };
            }
          )
          (registryFactor "user" users)
        ]
      );
      expected = "[\"H_axon01\",\"U_sini\"]";
    };
    test-entryof-with-a-long-name-addresses-a-node = {
      expr = gp.nodeAt good (
        gp.productN "cartesian" [
          (
            registryFactor "host" hosts
            // {
              entryOf = import (builtins.toFile "long-name.nix" (
                let
                  n = builtins.concatStringsSep "" (builtins.genList (_: "x") 1100);
                in
                "hosts: ${n}: hosts.${"$"}{${n}}"
              )) hosts;
            }
          )
          (registryFactor "user" users)
        ]
      );
      expected = "[\"H_axon01\",\"U_sini\"]";
    };
    test-explicit-identity-codec-addresses = {
      expr = gp.nodeAt {
        "0" = 1;
        "1" = "a";
      } pExplicitId;
      expected = "[1,\"a\"]";
    };
    test-bare-accessor-graph-refused = {
      expr =
        !(builtins.tryEval (
          gp.productN "cartesian" [
            {
              nodes = [ "a" ];
              edges = _: [ ];
              parent = _: null;
              nodeData = _: { };
            }
          ]
        )).success;
      expected = true;
    };
    test-malformed-graph-typo-refused = {
      expr =
        !(builtins.tryEval (
          gp.productN "cartesian" [
            {
              dim = "a";
              grahp = {
                nodes = [ "a" ];
                edges = _: [ ];
                parent = _: null;
                nodeData = _: { };
              };
            }
          ]
        )).success;
      expected = true;
    };
    test-pointwise-entryof-refuses-unknown-with-poison-nodes-untouched = {
      expr = {
        ok = gp.nodeAt { p = "x"; } pPoisonNodes;
        bad = !(builtins.tryEval (gp.nodeAt { p = "missing"; } pPoisonNodes)).success;
      };
      expected = {
        ok = "[\"x\"]";
        bad = true;
      };
    };
    test-lazy-custom-codec-leaves-graph-untouched = {
      expr =
        let
          p = gp.productN "cartesian" [
            {
              dim = "a";
              graph = throw "GRAPH";
              key = id: id;
              entryOf = id: id;
            }
          ];
        in
        {
          dims = p.product.dims;
          cell = gp.nodeAt { a = "x"; } p;
        };
      expected = {
        dims = [ "a" ];
        cell = "[\"x\"]";
      };
    };
  };
}
