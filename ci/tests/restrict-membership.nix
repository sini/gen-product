# restrict-membership (law P11): the restricted graph is the induced subgraph on members per the
# three-clause rule; predicate-only adjacency never enumerates (throwing-nodes fixture); explicit
# `cells` lists are first-seen-deduplicated, order preserved, never silently reordered; join
# enumeration (strategy 2) equals filtered full enumeration (strategy 3) as a set with pinned order;
# restrict∘restrict conjoins; `cell` on a non-member is a definition-time error.
{
  lib,
  genProduct,
  graph,
  ...
}:
let
  fx = import ./_fixtures/graphs.nix { inherit lib graph; };
  inherit (fx)
    registryFactor
    idFactor
    hosts
    users
    ;
  gp = genProduct;

  hf = registryFactor "host" hosts;
  uf = registryFactor "user" users;
  p = gp.productN "cartesian" [
    hf
    uf
  ];

  cellIds = prod: map (c: prod.product.cellOf c) (gp.nodeCoordinates prod);
  idSet = prod: lib.sort lib.lessThan (cellIds prod);

  # clause 1 — explicit cells.
  byCells = gp.restrict {
    cells = [
      {
        host = hosts.H_axon01;
        user = users.U_sini;
      }
      {
        host = hosts.H_blade01;
        user = users.U_vic;
      }
    ];
  } p;
  # clause 2 — relations (natural join).
  byRel = gp.restrict {
    relations = [
      {
        dims = [
          "host"
          "user"
        ];
        pairs = [
          {
            host = hosts.H_axon01;
            user = users.U_sini;
          }
          {
            host = hosts.H_axon02;
            user = users.U_vic;
          }
        ];
      }
    ];
  } p;
  # clause 3 — predicate.
  byPred = gp.restrict {
    predicate = coords: coords.user.id_hash == "U_sini";
  } p;

  # join (two covering relations) vs filtered-full (equivalent predicate).
  joinR = gp.restrict {
    relations = [
      {
        dims = [ "host" ];
        pairs = [
          { host = hosts.H_axon01; }
          { host = hosts.H_blade01; }
        ];
      }
      {
        dims = [ "user" ];
        pairs = [ { user = users.U_sini; } ];
      }
    ];
  } p;
  filterR = gp.restrict {
    predicate =
      coords:
      lib.elem coords.host.id_hash [
        "H_axon01"
        "H_blade01"
      ]
      && coords.user.id_hash == "U_sini";
  } p;

  # restrict∘restrict conjunction.
  conj = gp.restrict {
    predicate = coords: coords.host.id_hash == "H_axon01";
  } byPred;

  # predicate-only restriction over a throwing-nodes factor — adjacency must never enumerate.
  throwingGraph = {
    nodes = throw "P11: nodes must not be forced on the adjacency path";
    edges = id: if id == "t0" then [ "t1" ] else [ ];
    parent = _: null;
    nodeData = id: id;
  };
  tp =
    gp.restrict
      {
        predicate = _: true;
      }
      (
        gp.productN "cartesian" [
          (idFactor "t" throwingGraph)
          (idFactor "y" fx.gB)
        ]
      );

  nonMember = builtins.tryEval (
    gp.nodeAt {
      host = hosts.H_axon01;
      user = users.U_vic;
    } byCells
  );

  # cells-list order + dedup: given order preserved, first-seen dedup.
  ordered = gp.restrict {
    cells = [
      {
        host = hosts.H_blade01;
        user = users.U_vic;
      }
      {
        host = hosts.H_axon01;
        user = users.U_sini;
      }
      {
        host = hosts.H_blade01;
        user = users.U_vic;
      } # duplicate
    ];
  } p;

  # ── the membership index ──
  # An index's shape: attrset-ness and its distinct-key count. A key LIST (the rescan's shape) reads
  # isAttrs = false, keys = -1.
  shapeOf = i: {
    isAttrs = builtins.isAttrs i;
    keys = if builtins.isAttrs i then lib.length (builtins.attrNames i) else -1;
  };
  keysOf = i: builtins.attrNames i;
  cid =
    h: u:
    builtins.toJSON [
      h
      u
    ];

  # restrict ∘ restrict over two cells clauses (class member 3, `conjoin`) and over two relations.
  conjCells = gp.restrict {
    cells = [
      {
        host = hosts.H_axon01;
        user = users.U_sini;
      }
    ];
  } byCells;
  conjRels = gp.restrict {
    relations = [
      {
        dims = [ "user" ];
        pairs = [ { user = users.U_sini; } ];
      }
    ];
  } byRel;

  # Parity fixture: an 8×8 edgeless identity-codec product with hit and miss coordinates for every
  # clause shape. The expected answers come from a brute-force oracle over the raw membership data
  # (`lib.elem` on the declared lists), independent of the library's index.
  sqF =
    n:
    idFactor n {
      nodes = map (i: "${n}${toString i}") (lib.range 0 7);
      edges = _: [ ];
      parent = _: null;
      nodeData = id: id;
    };
  sq = gp.productN "cartesian" [
    (sqF "a")
    (sqF "b")
  ];
  at = i: j: {
    a = "a${toString i}";
    b = "b${toString j}";
  };
  sqCoords = lib.concatMap (i: map (at i) (lib.range 0 7)) (lib.range 0 7);
  diag = map (i: at i i) [
    0
    2
    4
    6
  ];
  anti = map (i: at i (7 - i)) (lib.range 0 4);
  sqCells = gp.restrict { cells = diag; } sq;
  sqRel = gp.restrict {
    relations = [
      {
        dims = [
          "a"
          "b"
        ];
        pairs = anti;
      }
    ];
  } sq;
  narrowCells = [
    (at 2 2)
    (at 3 3)
    (at 4 4)
  ];
  narrowRel = [
    (at 1 6)
    (at 5 5)
    (at 2 5)
  ];
  sqConjCells = gp.restrict { cells = narrowCells; } sqCells;
  sqConjRelCells = gp.restrict { cells = narrowRel; } sqRel;
  parity = [
    {
      r = sqCells;
      oracle = c: lib.elem c diag;
    }
    {
      r = sqRel;
      oracle = c: lib.elem c anti;
    }
    {
      r = sqConjCells;
      oracle = c: lib.elem c diag && lib.elem c narrowCells;
    }
    {
      r = sqConjRelCells;
      oracle = c: lib.elem c anti && lib.elem c narrowRel;
    }
  ];
  sortedIds = cs: lib.sort lib.lessThan (map sq.product.cellOf cs);
  answersOf = x: {
    accepted = map (c: (builtins.tryEval (gp.nodeAt c x.r)).success) sqCoords;
    members = sortedIds (gp.nodeCoordinates x.r);
  };
  oracleOf = x: {
    accepted = map x.oracle sqCoords;
    members = sortedIds (lib.filter x.oracle sqCoords);
  };

  # malformed membership: a pair / cell lacking a dim. `good` is a member, `bad` lacks `user`.
  good = {
    host = hosts.H_axon01;
    user = users.U_sini;
  };
  bad = {
    host = hosts.H_axon02;
  };
  malRel =
    pairs:
    gp.restrict {
      relations = [
        {
          dims = [
            "host"
            "user"
          ];
          inherit pairs;
        }
      ];
    } p;
  caught = v: (builtins.tryEval (builtins.deepSeq v v)).success;

  # ── rows are the factors' records ──
  # Entries carry an `env` a predicate reads; the lookups throw on an unknown id.
  envHosts = {
    h1 = {
      id_hash = "h1";
      name = "h1";
      env = "prod";
    };
    h2 = {
      id_hash = "h2";
      name = "h2";
      env = "dev";
    };
  };
  envUsers = lib.genAttrs [ "u1" "u2" ] (id: {
    id_hash = id;
    name = id;
  });
  # Returns `null` when absent (changed from `or (throw "no ${id}")` because `resolveNode`
  # signals absence by value rather than catching throws, so throws propagate as real errors).
  partialFactor = dim: reg: {
    inherit dim;
    graph = {
      nodes = builtins.attrNames reg;
      edges = _: [ ];
      parent = _: null;
      nodeData = id: reg.${id} or null;
    };
  };
  envP = gp.productN "cartesian" [
    (partialFactor "host" envHosts)
    (partialFactor "user" envUsers)
  ];
  current = {
    host = envHosts.h1;
    user = envUsers.u1;
  };
  # h1's id with a field that has since changed, and h1's id alone.
  outdated = current // {
    host = envHosts.h1 // {
      env = "dev";
    };
  };
  keyOnly = current // {
    host.id_hash = "h1";
  };
  removed = current // {
    host = {
      id_hash = "gone";
      name = "gone";
      env = "prod";
    };
  };
  isProd = c: c.host.env == "prod";
  isH1U1 = c: c.host.name == "h1" && c.user.name == "u1";
  covering = hostPair: userPair: [
    {
      dims = [ "host" ];
      pairs = [ hostPair ];
    }
    {
      dims = [ "user" ];
      pairs = [ userPair ];
    }
  ];
  members = m: gp.nodeCoordinates (gp.restrict m envP);
  # The listing and the point test, each `null` when it refuses.
  answered =
    m:
    let
      listing = builtins.tryEval (
        builtins.deepSeq (members m) (map (c: "${c.host.name}/${c.user.name}") (members m))
      );
      points = lib.filter (c: caught (gp.nodeAt c (gp.restrict m envP))) (
        lib.concatMap (host: map (user: { inherit host user; }) (builtins.attrValues envUsers)) (
          builtins.attrValues envHosts
        )
      );
    in
    {
      listed = if listing.success then listing.value else null;
      accepted = map (c: "${c.host.name}/${c.user.name}") points;
    };
in
{
  flake.tests.restrict-membership = {
    # A malformed pair or cell is a catchable refusal on every path that reads it, in both pair
    # orders; the named message is pinned in `ci/tests-error.nix`. `false` = tryEval caught it.
    test-malformed-membership-catchable = {
      expr = {
        malformedFirst = caught (
          gp.nodeAt good (malRel [
            bad
            good
          ])
        );
        malformedAfterMatch = caught (
          gp.nodeAt good (malRel [
            good
            bad
          ])
        );
        nonMember = caught (
          gp.nodeAt (good // { user = users.U_vic; }) (malRel [
            good
            bad
          ])
        );
        enumeration = caught (
          gp.nodeCoordinates (malRel [
            good
            bad
          ])
        );
        cells = caught (
          gp.nodeAt good (
            gp.restrict {
              cells = [
                good
                bad
              ];
            } p
          )
        );
        # the relation record itself: a missing `pairs`, an undeclared dim.
        relationShape = caught (
          gp.nodeCoordinates (gp.restrict { relations = [ { dims = [ "host" ]; } ]; } p)
        );
        undeclaredDim = caught (
          gp.nodeCoordinates (
            gp.restrict {
              relations = [
                {
                  dims = [ "rack" ];
                  pairs = [ { rack = "r0"; } ];
                }
              ];
            } p
          )
        );
      };
      expected = {
        malformedFirst = false;
        malformedAfterMatch = false;
        nonMember = false;
        enumeration = false;
        cells = false;
        relationShape = false;
        undeclaredDim = false;
      };
    };
    # the check fires when an element is forced, not when the restriction is built.
    test-malformed-membership-lazy = {
      expr = [
        (builtins.isAttrs (malRel (throw "pairs forced")))
        (builtins.isAttrs (gp.restrict { cells = throw "cells forced"; } p))
      ];
      expected = [
        true
        true
      ];
    };
    # An outdated or partial copy of a known entry stands for the current one: the listing returns the
    # factor's record, and the predicate reads it on every path.
    test-outdated-row-reads-as-the-current-entry = {
      expr = {
        outdated = members { cells = [ outdated ]; };
        keyOnly = members { cells = [ keyOnly ]; };
        pair = members { relations = covering { inherit (outdated) host; } { inherit (current) user; }; };
        firstSeen = members {
          cells = [
            outdated
            current
          ];
          predicate = isProd;
        };
      };
      expected = {
        outdated = [ current ];
        keyOnly = [ current ];
        pair = [ current ];
        firstSeen = [ current ];
      };
    };
    test-outdated-coordinate-is-addressed-as-the-current-entry =
      let
        prod = gp.restrict { predicate = isProd; } envP;
        id = gp.nodeAt current prod;
        free = gp.nodeAt { inherit (current) user; };
      in
      {
        expr = {
          point = gp.nodeAt outdated prod == id;
          sliceOfRestricted = free (gp.fiber "host" outdated.host prod);
          restrictedSlice = free (gp.restrict { predicate = isProd; } (gp.fiber "host" outdated.host envP));
        };
        expected = {
          point = true;
          sliceOfRestricted = builtins.toJSON [ "u1" ];
          restrictedSlice = builtins.toJSON [ "u1" ];
        };
      };
    # A coordinate that is not a node, and a column that is not one of the record's dims, are refused
    # by the listing and by the point test alike, also when a valid row stands beside them; the names
    # are pinned in `ci/tests-error.nix`. The last two are the live controls.
    test-listing-and-point-test-agree = {
      expr = {
        removedCell = answered {
          cells = [
            removed
            current
          ];
        };
        removedPair = answered {
          relations = covering { inherit (removed) host; } { inherit (current) user; };
        };
        removedPairPredicateFalse = answered {
          relations = [
            {
              dims = [
                "host"
                "user"
              ];
              pairs = [ removed ];
            }
          ];
          predicate = _: false;
        };
        extraCell = answered { cells = [ (current // { role = "admin"; }) ]; };
        extraPair = answered {
          relations = covering { inherit (current) host; } (current // { host = envHosts.h2; });
        };
        extraPairReversed = answered {
          relations = lib.reverseList (
            covering { inherit (current) host; } (current // { host = envHosts.h2; })
          );
        };
        # a relation of no dims: its rows are checked although its key reads nothing of them
        noDimsExtra = answered {
          relations = [
            {
              dims = [ ];
              pairs = [ { role = "admin"; } ];
            }
          ];
          predicate = isH1U1;
        };
        noDims = answered {
          relations = [
            {
              dims = [ ];
              pairs = [ { } ];
            }
          ];
          predicate = isH1U1;
        };
        cells = answered { cells = [ current ]; };
        pairs = answered { relations = covering { inherit (current) host; } { inherit (current) user; }; };
      };
      expected =
        let
          refused = {
            listed = null;
            accepted = [ ];
          };
          served = {
            listed = [ "h1/u1" ];
            accepted = [ "h1/u1" ];
          };
        in
        {
          removedCell = refused;
          removedPair = refused;
          removedPairPredicateFalse = refused;
          extraCell = refused;
          extraPair = refused;
          extraPairReversed = refused;
          noDimsExtra = refused;
          noDims = served;
          cells = served;
          pairs = served;
        };
    };
    test-clause1-cells = {
      expr = lib.length (gp.nodeCoordinates byCells);
      expected = 2;
    };
    test-clause2-relations = {
      expr = lib.length (gp.nodeCoordinates byRel);
      expected = 2;
    };
    test-clause3-predicate = {
      expr = lib.all (c: c.user.id_hash == "U_sini") (gp.nodeCoordinates byPred);
      expected = true;
    };
    # induced adjacency: an edge to a non-member is dropped. axon01/sini has no cartesian neighbour
    # among members (users/hosts here are edgeless factors), so its edge list is empty.
    test-induced-drops-nonmembers = {
      expr = byCells.edges (
        gp.nodeAt {
          host = hosts.H_axon01;
          user = users.U_sini;
        } byCells
      );
      expected = [ ];
    };
    # join (strategy 2) == filtered full (strategy 3) as a SET.
    test-join-equals-filter = {
      expr = idSet joinR;
      expected = idSet filterR;
    };
    # join enumeration is pinned (declared relation/pair order, row-major).
    test-join-pinned-order = {
      expr = map (c: c.host.id_hash) (gp.nodeCoordinates joinR);
      expected = [
        "H_axon01"
        "H_blade01"
      ];
    };
    # restrict∘restrict = intersection.
    test-conjunction = {
      expr = map (c: {
        h = c.host.id_hash;
        u = c.user.id_hash;
      }) (gp.nodeCoordinates conj);
      expected = [
        {
          h = "H_axon01";
          u = "U_sini";
        }
      ];
    };
    # predicate-only adjacency never enumerates the throwing-nodes product.
    test-predicate-adjacency-no-enumerate = {
      expr =
        (builtins.tryEval (
          builtins.deepSeq (tp.edges (
            gp.nodeAt {
              t = "t0";
              y = "b0";
            } tp
          )) true
        )).success;
      expected = true;
    };
    # cells list: first-seen dedup, given order preserved (no silent reorder).
    test-cells-order-dedup = {
      expr = map (c: {
        h = c.host.id_hash;
        u = c.user.id_hash;
      }) (gp.nodeCoordinates ordered);
      expected = [
        {
          h = "H_blade01";
          u = "U_vic";
        }
        {
          h = "H_axon01";
          u = "U_sini";
        }
      ];
    };
    # cell on a non-member throws.
    test-cell-non-member-errors = {
      expr = nonMember.success;
      expected = false;
    };
    # The membership index is a materialized attrset field of the normalized restriction record, one
    # attribute per DISTINCT key (`ordered` lists a cell twice) — not a key list scanned per probe.
    test-membership-index-is-an-attrset = {
      expr = {
        cells = shapeOf ordered.product.restriction.cellIndex;
        relations = map shapeOf byRel.product.restriction.relationIndexes;
        cellsLess = byRel.product.restriction.cellIndex;
      };
      expected = {
        cells = {
          isAttrs = true;
          keys = 2;
        };
        relations = [
          {
            isAttrs = true;
            keys = 2;
          }
        ];
        cellsLess = null;
      };
    };
    # Index answers equal the scan's: acceptance by `cell` over all 64 coordinates and the member set,
    # per clause shape, against the brute-force oracle. The hit counts pin that every shape has both
    # hits and misses.
    test-index-answers-agree-with-scan = {
      expr = {
        identical = map (x: answersOf x == oracleOf x) parity;
        hits = map (x: lib.length (lib.filter (b: b) (answersOf x).accepted)) parity;
      };
      expected = {
        identical = [
          true
          true
          true
          true
        ];
        hits = [
          4
          5
          2
          2
        ];
      };
    };
    # One sub-assertion per class member, each on a restriction that forces exactly that clause:
    # relationMatch (relations), isMember c1 (cells), conjoin (restrict ∘ restrict, which carries both
    # operands' indexes rather than re-deriving them).
    test-index-covers-all-three-class-members = {
      expr = {
        relationMatch = map keysOf byRel.product.restriction.relationIndexes;
        c1 = keysOf byCells.product.restriction.cellIndex;
        conjoin = {
          cellIndex = keysOf conjCells.product.restriction.cellIndex;
          relationIndexes = map keysOf conjRels.product.restriction.relationIndexes;
        };
      };
      expected = {
        relationMatch = [
          [
            (cid "H_axon01" "U_sini")
            (cid "H_axon02" "U_vic")
          ]
        ];
        c1 = [
          (cid "H_axon01" "U_sini")
          (cid "H_blade01" "U_vic")
        ];
        conjoin = {
          cellIndex = [ (cid "H_axon01" "U_sini") ];
          relationIndexes = [
            [
              (cid "H_axon01" "U_sini")
              (cid "H_axon02" "U_vic")
            ]
            [ (builtins.toJSON [ "U_sini" ]) ]
          ];
        };
      };
    };
  };
}
