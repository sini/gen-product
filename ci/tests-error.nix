# THE SECOND TEST OUTPUT — the cell whose `expr` CAN ABORT, and the runner that reads it.
#
# `test-not-a-node-throwing-entryof` pins that the fixture's real naive `entryOf = id: entries.${id}`
# (`ci/tests/_fixtures/graphs.nix`, binding `registryFactor`) raises an uncaught Nix EvalError on an unknown id_hash — that
# IS the point of the cell (MEASURED: `tryEval` does not catch a missing-attribute
# selection). `checks.default` (gen-harness's batch asserter, `flakeModule.nix:47-56`) forces every
# `expr` under `flake.tests` unconditionally and knows nothing of `expectedError`, so hosting this
# cell there crashed the whole gate rather than failing one cell (MEASURED batch-gate M-1, exec-gate
# report in den-ag-design). It is therefore outside that tree by
# construction, on its own output — the pattern gen-graph's `ci/flake.nix:22-28` states and
# gen-harness's own `ci/tests-error.nix` practises.
#
#   nix-unit --flake ./ci#tests        # the suites (this cell excluded)
#   nix-unit --flake ./ci#testsError   # this cell
{
  lib,
  genProduct,
  prelude,
  graph,
  ...
}:
let
  # gen-prelude's refusal text, composed with this library's own literal door, field and accepted
  # set: every assertion kept, none of gen-prelude's wording copied. Anchored at
  # both ends, so a grown or reordered accepted set turns the cell red.
  inherit (prelude) refusals;
  exactly = msg: "^" + prelude.escapeRegex msg + "$";
  fx = import ./tests/_fixtures/graphs.nix { inherit lib graph; };
  inherit (fx)
    registryFactor
    defaultFactor
    hosts
    users
    ;
  gp = genProduct;
  # Values for `isApplicable`: not applicable, unbounded, and what Nix applies as `leaf` (nested, a
  # functor-valued `__functor`, 32 steps, stacked `setFunctionArgs`).
  chain = n: leaf: if n == 0 then leaf else { __functor = _: chain (n - 1) leaf; };
  five = {
    __functor = _: 5;
  };
  self =
    let
      s = {
        __functor = self: self;
      };
    in
    s;
  bound = "a functor that reaches no function within 32 `__functor` steps";
  applicable = leaf: [
    { __functor = _: { __functor = _: leaf; }; }
    {
      __functor = {
        __functor = _: _: leaf;
      };
    }
    (chain 32 leaf)
    (lib.setFunctionArgs (lib.setFunctionArgs leaf { }) { })
  ];

  hf = registryFactor "host" hosts;
  uf = registryFactor "user" users;
  p = gp.productN "cartesian" [
    hf
    uf
  ];

  # ── factor-doors ──
  # The default codec (no `key`/`entryOf`) over gen-graph's total `fromRegistry` lookup.
  pDefault = gp.productN "cartesian" [
    (defaultFactor "host" hosts)
    (defaultFactor "user" users)
  ];
  # A factor whose `entryOf` represents absence by returning `null` (changed from
  # `or (throw "not a node: ${id}")` because `resolveNode` signals absence by value rather than
  # catching throws), overridden per cell so each door is exercised with every other part well-formed.
  explicitHost = {
    dim = "host";
    graph = {
      nodes = builtins.attrNames hosts;
      edges = _: [ ];
      parent = _: null;
      nodeData = id: hosts.${id};
    };
    key = e: e.id_hash;
    entryOf = id: hosts.${id} or null;
  };
  withHost =
    over:
    gp.productN "cartesian" [
      (explicitHost // over)
      uf
    ];
  goodCoords = {
    host = hosts.H_axon01;
    user = users.U_sini;
  };
  ghostHost = {
    host = {
      id_hash = "ghost";
      name = "ghost";
    };
    user = users.U_sini;
  };

  # not-a-node — the fixture's REAL naive idiom (`hf`/`p` above are built from `registryFactor`,
  # whose `entryOf = id: entries.${id}`) fed an unknown id_hash. The explicit-throw control and the
  # round-trip-mismatch scenario stay boolean and gate-safe, on `flake.tests`
  # (`ci/tests/identity-errors.nix`).
  notNodeNaiveUncaught = gp.nodeAt {
    host = {
      id_hash = "ghost";
      name = "ghost";
    };
    user = users.U_sini;
  } p;

  # malformed-membership — a relation pair lacking a dim of its relation, and a cell lacking a dim of
  # the product. Catchability (tryEval, both pair orders) is `ci/tests/restrict-membership.nix`.
  good = {
    host = hosts.H_axon01;
    user = users.U_sini;
  };
  bad = {
    host = hosts.H_axon02;
  };
  malformedPair = gp.nodeAt good (
    gp.restrict {
      relations = [
        {
          dims = [
            "host"
            "user"
          ];
          pairs = [
            good
            bad
          ];
        }
      ];
    } p
  );
  userPairs = pairs: [
    {
      dims = [ "user" ];
      inherit pairs;
    }
  ];
  malformedCell = gp.nodeAt good (
    gp.restrict {
      cells = [
        good
        bad
      ];
    } p
  );
in
{
  config = {
    flake.testsError.identity-errors = {
      test-not-a-node-throwing-entryof = {
        expr = notNodeNaiveUncaught;
        expectedError = {
          type = "EvalError";
          msg = "attribute 'ghost' missing";
        };
      };
    };
    # Each door pinned BY MESSAGE: a lazy door yields the same tryEval table while misnaming the
    # refusal (a shape defect reported as `not-a-node`), so success alone does not discriminate.
    # `expectedError.msg` is a regex: parentheses are escaped.
    flake.testsError.factor-doors = {
      # `key` and `entryOf` are admitted by what Nix can apply (gen-prelude
      # `isApplicable`, the fuelled `__functor` walk), and `entryOf`'s pattern is read where the node
      # id meets it (`applicablePatternOf`). Each refused value aborted on application before.
      test-key-functor-returning-a-non-function-is-refused-by-name = {
        expr = gp.nodeAt goodCoords (withHost {
          key = five;
        });
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — dim 'host': `key` is a set, not a function";
        };
      };
      test-entryof-functor-returning-a-non-function-is-refused-by-name = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = five;
        });
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — dim 'host': `entryOf` is a set, not a function";
        };
      };
      test-key-functor-returning-a-non-function-is-catchable = {
        expr =
          (builtins.tryEval (
            builtins.deepSeq (gp.nodeAt goodCoords (withHost {
              key = five;
            })) true
          )).success;
        expected = false;
      };
      test-entryof-functor-returning-a-non-function-is-catchable = {
        expr =
          (builtins.tryEval (
            builtins.deepSeq (gp.nodeAt goodCoords (withHost {
              entryOf = five;
            })) true
          )).success;
        expected = false;
      };
      test-self-returning-key-is-refused-naming-the-bound = {
        expr = gp.nodeAt goodCoords (withHost {
          key = self;
        });
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — dim 'host': `key` is ${bound}, not a function";
        };
      };
      test-33-level-entryof-is-refused-naming-the-bound = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = chain 33 explicitHost.entryOf;
        });
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — dim 'host': `entryOf` is ${bound}, not a function";
        };
      };
      test-entryof-nested-functor-pattern-formal-is-refused-by-name = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = {
            __functor = _: { __functor = _: { a }: a; };
          };
        });
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — dim 'host': `entryOf` takes a node id (a scalar), which a pattern formal cannot accept";
        };
      };
      test-applicable-key-and-entryof-are-served-as-their-lambda =
        let
          cell = over: (withHost over).nodeData (gp.nodeAt goodCoords (withHost over));
        in
        {
          expr =
            map (key: cell { inherit key; }) (applicable explicitHost.key)
            ++ map (entryOf: cell { inherit entryOf; }) (applicable explicitHost.entryOf);
          expected = builtins.genList (_: cell { }) 8;
        };
      test-default-codec-non-node-refused-by-name = {
        expr = gp.nodeAt ghostHost pDefault;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: not-a-node in dim 'host' — ghost";
        };
      };
      test-default-codec-non-attrset-refused-by-name = {
        expr = gp.nodeAt (goodCoords // { host = "axon-01"; }) pDefault;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: not-a-node in dim 'host' — <malformed-entry>";
        };
      };
      test-key-not-a-function = {
        expr = gp.nodeAt goodCoords (withHost {
          key = 5;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `key` is a int, not a function";
        };
      };
      test-entryof-not-a-function = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = 5;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `entryOf` is a int, not a function";
        };
      };
      test-key-functor-not-a-function = {
        expr = gp.nodeAt goodCoords (withHost {
          key.__functor = 1;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `key` is a set, not a function";
        };
      };
      test-key-returns-a-non-id = {
        expr = gp.nodeAt goodCoords (withHost {
          key = _: x: x;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `key` returned a lambda, not a node id \\(a scalar\\)";
        };
      };
      test-entryof-named-pattern-formal = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = { a }: a;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `entryOf` takes a node id \\(a scalar\\), which a pattern formal cannot accept";
        };
      };
      # The door reads the pattern through gen-prelude's `patternOf`, so
      # `{ ... }:`, which `functionArgs` reports as `{ }`, and a functor whose `__functor`
      # destructures are refused as a named formal is. They aborted inside the caller's body before.
      test-entryof-ellipsis-pattern-formal = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = { ... }: hosts.H_axon01;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `entryOf` takes a node id \\(a scalar\\), which a pattern formal cannot accept";
        };
      };
      test-entryof-functor-pattern-formal = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf.__functor = _: { a }: a;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `entryOf` takes a node id \\(a scalar\\), which a pattern formal cannot accept";
        };
      };
      test-entryof-empty-set-pattern-formal = {
        expr = gp.nodeAt goodCoords (withHost {
          entryOf = { }: hosts.H_axon01;
        });
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — dim 'host': `entryOf` takes a node id \\(a scalar\\), which a pattern formal cannot accept";
        };
      };
      test-residue-key-body-aborts = {
        expr = gp.nodeAt (goodCoords // { host = "axon-01"; }) (withHost { });
        expectedError = {
          type = "TypeError";
          msg = "expected a set but found a string: \"axon-01\"";
        };
      };
      test-bare-accessor-graph-refused-with-guidance = {
        expr = gp.productN "cartesian" [
          {
            nodes = [ "a" ];
            edges = _: [ ];
            parent = _: null;
            nodeData = _: { };
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-factor — factor at index 0 looks like a bare accessor-graph \\(missing 'graph' and 'dim'\\); wrap it as \\{ dim = \"…\"; graph = g; key = id: id; entryOf = id: id; \\} \\(note: the identity codec cannot tell a node from a non-node\\)";
        };
      };
      test-missing-graph-typo-refused-by-name = {
        expr = gp.productN "cartesian" [
          {
            dim = "a";
            grahp = {
              nodes = [ "a" ];
              edges = _: [ ];
              parent = _: null;
              nodeData = _: { };
            };
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — factor at index 0 is missing required field 'graph'";
        };
      };
      test-missing-dim-refused-by-name = {
        expr = gp.productN "cartesian" [
          {
            graph = {
              nodes = [ "a" ];
              edges = _: [ ];
              parent = _: null;
              nodeData = _: { };
            };
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — factor at index 0 is missing required field 'dim'";
        };
      };
      test-non-string-dim-refused-by-name = {
        expr = gp.productN "cartesian" [
          {
            dim = 1;
            graph = {
              nodes = [ "a" ];
              edges = _: [ ];
              parent = _: null;
              nodeData = _: { };
            };
          }
        ];
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-factor — factor at index 0: 'dim' is int, expected a string";
        };
      };
    };
    # P2 (R7): an unknown option of `quotient` is refused by name at `quotient opts`, and a missing
    # factor of the lexicographic sugar at its record's application.
    flake.testsError.p2-doors = {
      test-quotient-unknown-option-named = {
        expr = gp.quotient { keepSelfLoop = false; };
        expectedError = {
          type = "ThrownError";
          msg = exactly (
            refusals.unknownOption "gen-product.quotient" [ "key" "classData" "keepSelfLoops" ] "keepSelfLoop"
          );
        };
      };
      test-lexicographic-missing-factor-named = {
        expr = gp.lexicographic { major = registryFactor "host" hosts; };
        expectedError = {
          type = "ThrownError";
          msg = exactly (refusals.missingField "gen-product.lexicographic" [ "major" "minor" ] "minor");
        };
      };
    };
    # slice/fiber: a fixed coordinate that is not a node of its factor is refused by
    # the same named door as `cell`, naming the first offending dim in declared order.
    flake.testsError.slice-doors = {
      test-fiber-non-node-refused-by-name = {
        expr = (gp.fiber "host" ghostHost.host pDefault).nodes;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: not-a-node in dim 'host' — ghost";
        };
      };
      test-slice-non-node-refused-by-name = {
        expr =
          (gp.slice {
            host = hosts.H_axon01;
            user = ghostHost.host;
          } pDefault).nodes;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: not-a-node in dim 'user' — ghost";
        };
      };
    };
    flake.testsError.malformed-membership = {
      test-malformed-pair = {
        expr = malformedPair;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-membership — relations\\[0\\] \\(dims host, user\\) pair 1 lacks dim 'user' \\(has: host\\)";
        };
      };
      test-malformed-cell = {
        expr = malformedCell;
        expectedError = {
          type = "ThrownError";
          msg = "gen-product: malformed-membership — cells\\[1\\] lacks dim 'user' \\(has: host\\)";
        };
      };
      test-cell-extra-column = {
        expr = gp.nodeCoordinates (gp.restrict { cells = [ (good // { role = "admin"; }) ]; } p);
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-membership — cells[0] carries 'role', which is not one of its dims (host, user)";
        };
      };
      test-pair-extra-column-is-another-dim = {
        expr = gp.nodeCoordinates (gp.restrict { relations = userPairs [ good ]; } p);
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-membership — relations[0] (dims user) pair 0 carries 'host', which is not one of its dims (user)";
        };
      };
      test-row-not-an-attrset = {
        expr = gp.nodeCoordinates (
          gp.restrict {
            relations = [
              {
                dims = [ ];
                pairs = [ 5 ];
              }
            ];
          } p
        );
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: malformed-membership — relations[0] (dims ) pair 0 is a int, not an attrset of coordinates";
        };
      };
      test-cell-not-a-node = {
        expr = gp.nodeCoordinates (
          gp.restrict {
            cells = [
              goodCoords
              ghostHost
            ];
          } pDefault
        );
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: not-a-node in dim 'host' — ghost (cells[1])";
        };
      };
      test-pair-not-a-node = {
        expr = gp.nodeCoordinates (
          gp.restrict { relations = userPairs [ { user = ghostHost.host; } ]; } pDefault
        );
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: not-a-node in dim 'user' — ghost (relations[0] (dims user) pair 0)";
        };
      };
      test-point-test-not-a-node = {
        expr = gp.nodeAt goodCoords (
          gp.restrict {
            cells = [
              goodCoords
              ghostHost
            ];
          } pDefault
        );
        expectedError = {
          type = "ThrownError";
          msg = exactly "gen-product: not-a-node in dim 'host' — ghost (cells[1])";
        };
      };
    };
    # Option B structural-absence contract: `resolveNode` runs with no `tryEval`.
    # Every throw inside a demanded `id_hash`, `key`, `entryOf`, or `graph.nodeData` propagates
    # with its own message across every door that asks `notANode`, while structural absence
    # (non-attrset, missing `id_hash`, foreign or unregistered id, round-trip mismatch, or `null`
    # from `entryOf`) stays refused by name as `not-a-node`, and custom `key` returning `null`
    # stays `malformed-factor`.
    flake.testsError.resolve-node-errors =
      let
        missingOptMsg = "the option 'occurrences.public.domain' is used but not defined";
        brokenCoord = {
          id_hash = throw missingOptMsg;
          name = "public";
        };
        brokenCoords = {
          host = brokenCoord;
          user = users.U_sini;
        };
        abortedCoord = {
          id_hash = ({ }).missing;
          name = "aborted";
        };
        dHost = defaultFactor "host" hosts;
        dUser = defaultFactor "user" users;
        pTensor = gp.tensor dHost dUser;
        pStrong = gp.strong dHost dUser;
        pLex = gp.lexicographic {
          major = dHost;
          minor = dUser;
        };
        # `mkGraph` whose `nodeData` map fails on a broken sibling `public` when valid `admin` is looked up.
        pBrokenMkGraph = gp.cartesian {
          dim = "host";
          graph = graph.mkGraph {
            nodeData = builtins.listToAttrs [
              {
                name = hosts.H_axon01.id_hash;
                value = hosts.H_axon01;
              }
              {
                name = brokenCoord.id_hash;
                value = brokenCoord;
              }
            ];
            edges = [ ];
          };
        } dUser;
        pForged = gp.cartesian {
          dim = "host";
          graph = {
            nodes = [ hosts.H_axon01.id_hash ];
            edges = _: [ ];
            parent = _: null;
            nodeData = _: {
              id_hash = "H_forged";
              name = "forged";
            };
          };
        } dUser;
      in
      {
        # ── Demanded broken `id_hash` propagates verbatim across EVERY door that asks `notANode` ──
        test-broken-id-cartesian = {
          expr = gp.nodeAt brokenCoords pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-tensor = {
          expr = gp.nodeAt brokenCoords pTensor;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-strong = {
          expr = gp.nodeAt brokenCoords pStrong;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-lexicographic = {
          expr = gp.nodeAt brokenCoords pLex;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-slice = {
          expr = (gp.slice { host = brokenCoord; } pDefault).nodes;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-fiber = {
          expr = (gp.fiber "host" brokenCoord pDefault).nodes;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-containment-chain = {
          expr = gp.containmentChain brokenCoords (gp.linearizeByDimOrder [
            "host"
            "user"
          ]) pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-restrict-cells = {
          expr = gp.nodeCoordinates (
            gp.restrict {
              cells = [
                goodCoords
                brokenCoords
              ];
            } pDefault
          );
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-restrict-point-test = {
          expr = gp.nodeAt goodCoords (
            gp.restrict {
              cells = [
                goodCoords
                brokenCoords
              ];
            } pDefault
          );
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        test-broken-id-restrict-relations = {
          expr = gp.nodeCoordinates (
            gp.restrict {
              relations = [
                {
                  dims = [ "host" ];
                  pairs = [ { host = brokenCoord; } ];
                }
              ];
            } pDefault
          );
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        # Demanded valid coordinate over `mkGraph` whose `nodeData` fails on a broken sibling:
        # surfaces the broken sibling's error instead of blaming the valid coordinate as `not-a-node`.
        test-broken-mkgraph-nodedata-does-not-blame-valid-coord = {
          expr = gp.nodeAt goodCoords pBrokenMkGraph;
          expectedError = {
            type = "ThrownError";
            msg = exactly missingOptMsg;
          };
        };
        # ── Wrong programs: callers still throwing in `entryOf`, `nodeData`, `key`, or canonical entry ──
        test-throwing-custom-entryof-propagates = {
          expr = gp.nodeAt ghostHost (withHost {
            entryOf = id: hosts.${id} or (throw "caller-entryof-missing: ${id}");
          });
          expectedError = {
            type = "ThrownError";
            msg = exactly "caller-entryof-missing: ghost";
          };
        };
        test-throwing-default-nodedata-propagates = {
          expr = gp.nodeAt ghostHost (
            gp.cartesian {
              dim = "host";
              graph = {
                nodes = builtins.attrNames hosts;
                edges = _: [ ];
                parent = _: null;
                nodeData = id: hosts.${id} or (throw "caller-nodedata-missing: ${id}");
              };
            } dUser
          );
          expectedError = {
            type = "ThrownError";
            msg = exactly "caller-nodedata-missing: ghost";
          };
        };
        test-throwing-custom-key-propagates = {
          expr =
            gp.nodeAt
              (
                goodCoords
                // {
                  host = {
                    name = "nohash";
                  };
                }
              )
              (withHost {
                key = e: e.id_hash or (throw "caller-key-missing");
              });
          expectedError = {
            type = "ThrownError";
            msg = exactly "caller-key-missing";
          };
        };
        test-throwing-canonical-entry-id-propagates = {
          expr = gp.nodeAt goodCoords (
            gp.cartesian {
              dim = "host";
              graph = {
                nodes = [ hosts.H_axon01.id_hash ];
                edges = _: [ ];
                parent = _: null;
                nodeData = _: {
                  id_hash = throw "canonical-id-broken";
                  name = "axon-01";
                };
              };
            } dUser
          );
          expectedError = {
            type = "ThrownError";
            msg = exactly "canonical-id-broken";
          };
        };
        # ── Genuine non-nodes and malformed inputs still refused by name as today ──
        test-scalar-int-refused-as-not-a-node = {
          expr = gp.nodeAt (goodCoords // { host = 42; }) pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — <malformed-entry>";
          };
        };
        test-foreign-entry-refused-as-not-a-node = {
          expr = gp.nodeAt (goodCoords // { host = users.U_sini; }) pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — sini";
          };
        };
        test-malformed-entry-no-id-hash-refused-as-not-a-node = {
          expr = gp.nodeAt (
            goodCoords
            // {
              host = {
                name = "nohash";
              };
            }
          ) pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — nohash";
          };
        };
        test-unregistered-id-tensor-refused-as-not-a-node = {
          expr = gp.nodeAt ghostHost pTensor;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — ghost";
          };
        };
        test-unregistered-id-strong-refused-as-not-a-node = {
          expr = gp.nodeAt ghostHost pStrong;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — ghost";
          };
        };
        test-unregistered-id-lexicographic-refused-as-not-a-node = {
          expr = gp.nodeAt ghostHost pLex;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — ghost";
          };
        };
        test-unregistered-id-containment-chain-refused-as-not-a-node = {
          expr = gp.containmentChain ghostHost (gp.linearizeByDimOrder [
            "host"
            "user"
          ]) pDefault;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — ghost";
          };
        };
        test-forged-roundtrip-refused-as-not-a-node = {
          expr = gp.nodeAt goodCoords pForged;
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — axon-01";
          };
        };
        test-custom-key-returning-null-stays-malformed-factor = {
          expr = gp.nodeAt goodCoords (withHost {
            key = _: null;
          });
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: malformed-factor — dim 'host': `key` returned a null, not a node id (a scalar)";
          };
        };
        # ── Entry whose identity ABORTS (EvalError — never caught by `tryEval` before or after) ──
        test-aborting-id-hash-stays-eval-error = {
          expr = gp.nodeAt (goodCoords // { host = abortedCoord; }) pDefault;
          expectedError = {
            type = "EvalError";
            msg = "attribute 'missing' missing";
          };
        };
        # ── `entryAt`: `entryOf` returning `null` is refused by name on every reading path, never served as `null` ──
        test-absent-id-in-nodes-refused-by-nodeCoordinates =
          let
            pStale = gp.cartesian {
              dim = "host";
              graph = {
                nodes = [
                  hosts.H_axon01.id_hash
                  "ghost"
                ];
                edges = _: [ ];
                parent = _: null;
                nodeData = id: hosts.${id} or null;
              };
            } dUser;
          in
          {
            expr = gp.nodeCoordinates pStale;
            expectedError = {
              type = "ThrownError";
              msg = exactly "gen-product: not-a-node in dim 'host' — \"ghost\"";
            };
          };
        test-absent-id-refused-by-coordsOf =
          let
            pNull = gp.cartesian {
              dim = "host";
              graph = {
                nodes = [ hosts.H_axon01.id_hash ];
                edges = _: [ ];
                parent = _: null;
                nodeData = id: hosts.${id} or null;
              };
            } dUser;
          in
          {
            expr = (gp.coordsOf "[\"ghost\",\"U_sini\"]" pNull).host;
            expectedError = {
              type = "ThrownError";
              msg = exactly "gen-product: not-a-node in dim 'host' — \"ghost\"";
            };
          };
        test-absent-id-refused-by-nodeData-and-ofCell =
          let
            pNull = gp.cartesian {
              dim = "host";
              graph = {
                nodes = [ hosts.H_axon01.id_hash ];
                edges = _: [ ];
                parent = _: null;
                nodeData = id: hosts.${id} or null;
              };
            } dUser;
          in
          {
            expr = (gp.projectTo "host" pNull).projection.ofCell "[\"ghost\",\"U_sini\"]";
            expectedError = {
              type = "ThrownError";
              msg = exactly "gen-product: not-a-node in dim 'host' — \"ghost\"";
            };
          };
        test-absent-id-refused-by-restricted-edges =
          let
            pEdgeToGhost = gp.restrict { predicate = c: c.host.name == "axon-01"; } (
              gp.cartesian {
                dim = "host";
                graph = {
                  nodes = [ hosts.H_axon01.id_hash ];
                  edges = id: if id == hosts.H_axon01.id_hash then [ "ghost" ] else [ ];
                  parent = _: null;
                  nodeData = id: hosts.${id} or null;
                };
              } dUser
            );
          in
          {
            expr = pEdgeToGhost.edges (gp.nodeAt goodCoords pEdgeToGhost);
            expectedError = {
              type = "ThrownError";
              msg = exactly "gen-product: not-a-node in dim 'host' — \"ghost\"";
            };
          };
        # Re-handing a normalized default-key factor from `pg.product.factors` preserves `not-a-node` wording.
        test-rehanded-default-factor-preserves-not-a-node-words = {
          expr = gp.nodeAt ghostHost (gp.cartesian pDefault.product.factors.host dUser);
          expectedError = {
            type = "ThrownError";
            msg = exactly "gen-product: not-a-node in dim 'host' — ghost";
          };
        };
      };
  };
}
