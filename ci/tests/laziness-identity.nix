# laziness-identity: pointwise demand discipline with structural absence (no `tryEval` in
# `resolveNode`). Unrelated broken entries and poisoned sibling payloads stay unread when
# addressing a good node, while explicit `null` absence and round-trip mismatches still yield
# catchable `not-a-node` refusals.
{
  lib,
  genProduct,
  graph,
  ...
}:
let
  gp = genProduct;
  fails = e: !(builtins.tryEval (builtins.deepSeq e true)).success;

  admin = {
    id_hash = "occ:admin";
    name = "admin";
    unused = throw "POISON_ADMIN_UNUSED";
  };
  brokenPublic = {
    id_hash = throw "the option 'occurrences.public.domain' is used but not defined";
    name = "public";
  };
  siblingPoison = {
    id_hash = "occ:sib";
    name = "sib";
    unused = throw "POISON_SIBLING_PAYLOAD";
  };
  p1 = {
    id_hash = "p1";
    name = "p1";
  };
  pFactor = {
    dim = "prov";
    graph = graph.mkGraph {
      nodeData.p1 = p1;
      edges = [ ];
    };
  };

  # Pointwise factor whose `nodes` throws and whose registry contains a broken sibling `public`:
  # demanding `admin` never reads `graph.nodes` or `brokenPublic.id_hash`.
  pointwiseOccFactor = {
    dim = "occ";
    graph = {
      nodes = throw "POISON_GRAPH_NODES";
      edges = _: [ ];
      parent = _: null;
      nodeData = id: if id == admin.id_hash then admin else null;
    };
  };
  pgPointwise = gp.cartesian pointwiseOccFactor pFactor;

  # `fromRegistry` factor with a sibling carrying a poisoned payload: demanding `admin` never
  # forces the sibling's payload or `admin`'s own unused field.
  registryOccFactor = {
    dim = "occ";
    graph = graph.fromRegistry { } (_: _: [ ]) {
      ${admin.id_hash} = admin;
      ${siblingPoison.id_hash} = siblingPoison;
    };
  };
  pgRegistry = gp.cartesian registryOccFactor pFactor;

  # `entryOf = id: entries.${id} or null` custom codec beside a round-trip mismatching factor.
  nullEntries = {
    ${admin.id_hash} = admin;
  };
  pgNull = gp.cartesian {
    dim = "occ";
    graph = {
      nodes = [ admin.id_hash ];
      edges = _: [ ];
      parent = _: null;
      nodeData = id: nullEntries.${id} or null;
    };
    key = e: e.id_hash;
    entryOf = id: nullEntries.${id} or null;
  } pFactor;

  pgForged = gp.cartesian {
    dim = "occ";
    graph = {
      nodes = [ admin.id_hash ];
      edges = _: [ ];
      parent = _: null;
      nodeData = _: {
        id_hash = "occ:forged";
        name = "forged";
      };
    };
  } pFactor;
in
{
  flake.tests.laziness-identity = {
    # Pointwise addressing leaves `graph.nodes`, unrelated broken `public.id_hash`, and `admin.unused` unread.
    test-pointwise-good-node-leaves-broken-sibling-and-nodes-unread = {
      expr = gp.nodeAt {
        occ = admin;
        prov = p1;
      } pgPointwise;
      expected = "[\"occ:admin\",\"p1\"]";
    };
    test-pointwise-slice-and-fiber-leave-broken-sibling-unread = {
      expr = {
        fiberDims = (gp.fiber "occ" admin pgPointwise).product.dims;
        sliceDims = (gp.slice { occ = admin; } pgPointwise).product.dims;
        chainLen = lib.length (
          gp.containmentChain
            {
              occ = admin;
              prov = p1;
            }
            (gp.linearizeByDimOrder [
              "occ"
              "prov"
            ])
            pgPointwise
        );
      };
      expected = {
        fiberDims = [ "prov" ];
        sliceDims = [ "prov" ];
        chainLen = 4;
      };
    };
    # `fromRegistry` addressing leaves sibling poisoned payloads and own unused fields unread.
    test-registry-good-node-leaves-poison-sibling-payload-unread = {
      expr = gp.nodeAt {
        occ = admin;
        prov = p1;
      } pgRegistry;
      expected = "[\"occ:admin\",\"p1\"]";
    };
    # Structural `null` absence on `entryOf` addresses good nodes and refuses unknown ids catchably.
    test-null-entryof-good-and-absent = {
      expr = {
        ok = gp.nodeAt {
          occ = admin;
          prov = p1;
        } pgNull;
        absent = fails (
          gp.nodeAt {
            occ = {
              id_hash = "occ:ghost";
              name = "ghost";
            };
            prov = p1;
          } pgNull
        );
      };
      expected = {
        ok = "[\"occ:admin\",\"p1\"]";
        absent = true;
      };
    };
    # Demanding a broken `id_hash` throws (exact message pinned in `ci/tests-error.nix`).
    test-demanded-broken-identity-fails = {
      expr = fails (
        gp.nodeAt {
          occ = brokenPublic;
          prov = p1;
        } pgPointwise
      );
      expected = true;
    };
    # Forged / round-trip-mismatching canonical entry is refused catchably.
    test-forged-roundtrip-refused = {
      expr = fails (
        gp.nodeAt {
          occ = admin;
          prov = p1;
        } pgForged
      );
      expected = true;
    };
    # `entryAt`: `null` returned by `entryOf` on a stale id is refused catchably by listing, slices,
    # `coordsOf`, `nodeData`, and `projectTo.ofCell`, never served as `{ occ = null; }`.
    test-entryAt-refuses-null-on-listing-and-coordsOf =
      let
        pStale = gp.cartesian {
          dim = "occ";
          graph = {
            nodes = [
              admin.id_hash
              "occ:ghost"
            ];
            edges = _: [ ];
            parent = _: null;
            nodeData = id: nullEntries.${id} or null;
          };
        } pFactor;
      in
      {
        expr = {
          listingRefused = fails (gp.nodeCoordinates pStale);
          sliceListingRefused = fails (gp.nodeCoordinates (gp.fiber "prov" p1 pStale));
          coordsOfRefused = fails (gp.coordsOf "[\"occ:ghost\",\"p1\"]" pStale).occ;
          nodeDataRefused = fails (pStale.nodeData "[\"occ:ghost\",\"p1\"]").occ;
          ofCellRefused = fails ((gp.projectTo "occ" pStale).projection.ofCell "[\"occ:ghost\",\"p1\"]");
          validCoordsOfServed = (gp.coordsOf "[\"occ:admin\",\"p1\"]" pStale).occ.id_hash;
        };
        expected = {
          listingRefused = true;
          sliceListingRefused = true;
          coordsOfRefused = true;
          nodeDataRefused = true;
          ofCellRefused = true;
          validCoordsOfServed = "occ:admin";
        };
      };
    # A normalized default-key factor given a new `key` uses the new key (never keeps a stale `defaultKey`).
    test-rehanded-factor-with-new-key-uses-new-key =
      let
        pgRekeyed = gp.cartesian (
          pgRegistry.product.factors.occ
          // {
            key = e: "occ:" + e.name;
          }
        ) pFactor;
      in
      {
        expr = gp.nodeAt {
          occ = {
            name = "admin";
          };
          prov = p1;
        } pgRekeyed;
        expected = "[\"occ:admin\",\"p1\"]";
      };
  };
}
