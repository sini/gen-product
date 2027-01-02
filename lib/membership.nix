# gen-product — lib/membership.nix : the membership relation of a restricted (sparse) sub-product,
# plus lattice enumeration.
#
# A membership record is data — { cells ? null; relations ? [ ]; predicate ? (_: true); }. `restrict`
# CONSUMES it; emitting membership from policies is den-hoag wiring, never this library's concern
# (structural stratum only). A cell c is a member iff all three clauses hold:
#   1. cells == null OR c ∈ cells (by cellId);
#   2. for every relation r, the projection of c onto r.dims occurs in r.pairs (natural join —
#      relations conjoin, pairs within a relation are alternatives);
#   3. predicate (coords of c) is true.
# The factors own the coordinates: a listed cell or pair names nodes, and what the clauses read and
# enumeration returns are the factors' entries for them, never the listed records' other fields.
#
# Enumeration follows a normative order of preference (strategies 1/2/3) so that a well-specified
# sparse fleet never materializes the full product; the adjacency path uses only the point test
# `isMember`, so `edges` of a predicate-restricted product never enumerates.
{ prelude, factor }:
let
  inherit (prelude)
    map
    filter
    elem
    elemAt
    foldl'
    concatMap
    all
    unique
    tail
    listToAttrs
    imap0
    dedupByKey
    isAttrs
    attrNames
    concatStringsSep
    head
    ;
  inherit (builtins)
    toJSON
    fromJSON
    mapAttrs
    removeAttrs
    ;
  inherit (factor) entryAt resolveNode refuseNotANode;

  # A `def` here is { kind; dims; factorsByDim; factorsList; }.
  keyTuple =
    def: dims: coords:
    map (d: (def.factorsByDim.${d}).key coords.${d}) dims;

  fullCellId = def: coords: toJSON (keyTuple def def.dims coords);

  # A membership index is an attrset keyed by the cellId codec, so a probe is one attribute lookup
  # instead of a scan of a key list re-derived per probe. The value is `true` — presence is the whole
  # datum. `null` when there is no cells clause, so the `== null` short-circuit guards the lookup.
  # The row is forced beside its key: a row of no dims has a key that reads nothing of it.
  indexOfCells =
    def: cs:
    if cs == null then
      null
    else
      listToAttrs (
        map (c: {
          name = builtins.seq c (fullCellId def c);
          value = true;
        }) cs
      );

  indexOfRelation =
    def: relation:
    listToAttrs (
      map (p: {
        name = builtins.seq p (toJSON (keyTuple def relation.dims p));
        value = true;
      }) relation.pairs
    );

  # The membership-row door (ADR-0025 item 1). A cell or pair names one node per dim of its record, so
  # it is refused by name when it is not an attrset, lacks a dim, carries a column that is not one of
  # its dims, or names a coordinate that is not a node of its factor. An extra column is refused rather
  # than ignored: in a join it could stand for another relation's dim. The row that passes holds the
  # factors' own entries, so an outdated copy of a known entry reads as the current one, and
  # enumeration and the point test see the same record.
  #
  # Every reader of a record's elements — both index thunks, the join, strategy 1 — reads the
  # normalized lists, so the check sits on their ELEMENTS: it fires when an element is forced and not
  # before, so a restriction whose pairs or cells are never probed still constructs. Forcing a row
  # checks all of its dims, and never forces an entry beyond what `key` reads.
  rowOf =
    def: dims: where: x:
    let
      has = if isAttrs x then concatStringsSep ", " (attrNames x) else builtins.typeOf x;
      missing = filter (d: !(isAttrs x && x ? ${d})) dims;
      extra = attrNames (removeAttrs x dims);
      nodes = mapAttrs (d: resolveNode def.factorsByDim.${d}) x;
      stray = filter (d: nodes.${d} == null) dims;
    in
    if missing != [ ] then
      throw "gen-product: malformed-membership — ${where} lacks dim '${head missing}' (has: ${has})"
    else if !(isAttrs x) then
      throw "gen-product: malformed-membership — ${where} is a ${builtins.typeOf x}, not an attrset of coordinates"
    else if extra != [ ] then
      throw "gen-product: malformed-membership — ${where} carries '${head extra}', which is not one of its dims (${concatStringsSep ", " dims})"
    else if stray != [ ] then
      refuseNotANode " (${where})" def (head stray) x
    else
      mapAttrs (_: n: n.entry) nodes;

  checkRelation =
    def: i: r:
    let
      where = "relations[${toString i}]";
    in
    if !(isAttrs r && r ? dims && r ? pairs) then
      throw "gen-product: malformed-membership — ${where} must have `dims` and `pairs`"
    else
      let
        unknown = filter (d: !(elem d def.dims)) r.dims;
      in
      if unknown != [ ] then
        throw "gen-product: malformed-membership — ${where} names undeclared dim '${head unknown}'"
      else
        r
        // {
          pairs = imap0 (
            j: rowOf def r.dims "${where} (dims ${concatStringsSep ", " r.dims}) pair ${toString j}"
          ) r.pairs;
        };

  # The normalized record carries its own membership indexes (ADR-0012 clause 2: a derived view's
  # materialized result may be a field of the record it is derived from). They are derived here, where
  # the record is built, so every `isMember` caller reads the same index whatever its application
  # shape. Both are thunks: an unprobed restriction builds no index, a cells-less one no cell index.
  # `relationIndexes` is parallel to `relations`.
  normalizeMembership =
    def: m:
    let
      rawCells = m.cells or null;
      cells =
        if rawCells == null then null else imap0 (i: rowOf def def.dims "cells[${toString i}]") rawCells;
      relations = imap0 (checkRelation def) (m.relations or [ ]);
    in
    {
      inherit cells relations;
      predicate = m.predicate or (_: true);
      cellIndex = indexOfCells def cells;
      relationIndexes = map (indexOfRelation def) relations;
    };

  relationMatch =
    def: relation: index: coords:
    index ? ${toJSON (keyTuple def relation.dims coords)};

  # Point test — the strategy-free membership oracle used on the adjacency path (never enumerates).
  isMember =
    def: restriction: coords:
    if restriction == null then
      true
    else
      let
        c1 = restriction.cellIndex == null || restriction.cellIndex ? ${fullCellId def coords};
        c2 = all (x: x) (
          imap0 (
            i: r: relationMatch def r (elemAt restriction.relationIndexes i) coords
          ) restriction.relations
        );
        c3 = restriction.predicate coords;
      in
      c1 && c2 && c3;

  # Conjoin two normalized restrictions (restrict∘restrict — the induced-subgraph intersection). The
  # combined record stays cells/relations-shaped so enumeration keeps its hints; both cells clauses
  # are additionally re-checked in the predicate so no member escapes either constraint.
  # Both operands are normalized records, so their indexes are already fields: the combined record
  # reuses them rather than re-deriving.
  conjoin = def: r: m: {
    cells = if m.cells != null then m.cells else r.cells;
    cellIndex = if m.cells != null then m.cellIndex else r.cellIndex;
    relations = r.relations ++ m.relations;
    relationIndexes = r.relationIndexes ++ m.relationIndexes;
    predicate =
      c:
      r.predicate c
      && m.predicate c
      && (r.cellIndex == null || r.cellIndex ? ${fullCellId def c})
      && (m.cellIndex == null || m.cellIndex ? ${fullCellId def c});
  };

  # Full row-major lattice enumeration: declared factor order, last dimension varying fastest, each
  # factor's own `nodes` order preserved. Forces every factor node list — the en-masse operation, the
  # documented exception to the Kahn 1974 demand discipline.
  enumerateFull =
    def:
    foldl' (
      acc: d:
      let
        f = def.factorsByDim.${d};
        entries = map (entryAt f) f.graph.nodes;
      in
      concatMap (partial: map (e: partial // { ${d} = e; }) entries) acc
    ) [ { } ] def.dims;

  # First-seen deduplication by cellId, given order preserved (B5 discipline, no silent reorder):
  # gen-prelude's `dedupByKey`, the linear key→first-index table, keyed by the cell codec.
  #
  # Specialized on `def` rather than parametric in a `keyFn`: the index needs its keys to be attribute
  # names, and applying `fullCellId def` here makes that string codomain a type fact of the codec
  # (`toJSON` of the key tuple) instead of a caller precondition whose violation is a bare
  # `listToAttrs` type abort. The codec never yields `null`, so `dedupByKey`'s keep-every-null-key
  # arm is unreachable from here.
  firstSeenById = def: dedupByKey (fullCellId def);

  relationsCoverAll =
    def: restriction:
    let
      covered = unique (concatMap (r: r.dims) restriction.relations);
    in
    restriction.relations != [ ] && all (d: elem d covered) def.dims;

  # Strategy 2 — relational join. Seed with the first declared relation's pairs, extend each partial
  # tuple across the remaining relations in declared order (shared dims must agree). Deterministic and
  # never materializes the full product.
  #
  # The extension is an EQUIJOIN and is evaluated by index, not by nested scan: each relation step
  # groups its probe side (`r.pairs`) once on the shared-dim key and every partial does one lookup.
  # The probe key is the cellId's own codec (`keyTuple` + toJSON), so a join probe and a cellId cannot
  # disagree about what a coordinate is.
  #
  # `partial // pair` is a join only because a normalized pair holds exactly `r.dims` (`rowOf`): every
  # attribute the pair brings is either a new dim or one the probe key already matched.
  #
  # The shared-dim set is computed PER PARTIAL and the probe side indexed per distinct partial SHAPE,
  # not on the relation's declared dims: a partial holds only the dims joined so far, and the declared
  # ones would read an attribute it does not have. The accumulator is homogeneous, so there is one
  # shape and one index.
  #
  # Order is the scan form's: the outer `concatMap` still runs over `acc` in order, and
  # `builtins.groupBy` preserves `r.pairs` order within a bucket. Disjoint dims (`shared == [ ]`) key
  # every pair and every partial alike, giving one bucket and the cross product — the same expression
  # rather than a special case.
  joinEnumerate =
    def: restriction:
    let
      relations = restriction.relations;
      seed = (elemAt relations 0).pairs;
      sharedOf = r: partial: filter (d: builtins.hasAttr d partial) r.dims;
      keyOn = dims: coords: toJSON (keyTuple def dims coords);
      extend =
        acc: r:
        let
          byShape = builtins.groupBy (partial: toJSON (sharedOf r partial)) acc;
          indexFor = builtins.mapAttrs (
            shapeKey: _: builtins.groupBy (keyOn (fromJSON shapeKey)) r.pairs
          ) byShape;
        in
        concatMap (
          partial:
          let
            shared = sharedOf r partial;
          in
          map (pair: partial // pair) (indexFor.${toJSON shared}.${keyOn shared partial} or [ ])
        ) acc;
      joined = foldl' extend seed (tail relations);
    in
    # A row is forced before the predicate, so one a predicate ignores is still checked.
    firstSeenById def (filter (c: builtins.seq c (restriction.predicate c)) joined);

  enumerateMembers =
    def: restriction:
    if restriction == null then
      enumerateFull def
    else if restriction.cells != null then
      # Strategy 1 — explicit cells, first-seen deduplicated by cellId, given order preserved
      # (no silent reorder, B5 discipline), then filtered by clauses (2) and (3).
      filter (isMember def restriction) (firstSeenById def restriction.cells)
    else if relationsCoverAll def restriction then
      joinEnumerate def restriction
    else
      # Strategy 3 — filter the full-product enumeration. Documented O(Π |V_i|) cost.
      filter (isMember def restriction) (enumerateFull def);

  # The member set is a property of (def, restriction) ALONE: `enumerateFull`'s signature is `def:`
  # and `enumerateMembers`'s is `def: restriction:`, so neither takes a `base` and neither can read
  # one. Naming the set once here is what lets every view over the same (def, restriction) — a whole
  # product and all of its slices — share ONE enumeration instead of re-deriving it per view. It is
  # not a cache beside a query: there is a single derivation, views take it as a required argument,
  # and no configuration selects a second one.
  #
  # `fibersByDim` answers a slice by lookup instead of by filter. A slice fixes one coordinate per
  # base dim, so the members it speaks about are exactly the preimage of the projection π_d over that
  # coordinate — the fiber. Each entry is a thunk, so a dim nobody slices on is never grouped and a
  # product that is only enumerated pays nothing for it. The bucket key is the cellId's codec, whose
  # declared injectivity on each factor's id domain is what makes a bucket exactly the preimage
  # rather than a subset of it.
  enumerationOf =
    def: restriction:
    let
      members = if restriction == null then enumerateFull def else enumerateMembers def restriction;
    in
    {
      inherit members;
      fibersByDim = listToAttrs (
        map (d: {
          name = d;
          value = builtins.groupBy (c: toJSON ((def.factorsByDim.${d}).key c.${d})) members;
        }) def.dims
      );
    };
in
{
  inherit
    keyTuple
    fullCellId
    normalizeMembership
    isMember
    conjoin
    enumerateFull
    enumerateMembers
    enumerationOf
    firstSeenById
    ;
}
