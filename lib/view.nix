# gen-product — lib/view.nix : the product accessor-graph (`<pgraph>`) builder.
#
# A product IS an accessor-graph — every gen-graph query { edges, parent, nodes, nodeData } works on
# it unchanged — extended with a `product` metadata field that gen-product's own operations read.
# One builder, `mkView`, produces the full product, its slices, and its restrictions uniformly: a view
# is characterized by (def, base, restriction) where
#   def         = { kind; dims; factorsByDim; factorsList; } — the immutable full product definition;
#   base        = fixed coordinates (entries) over a subset of dims — nonempty on a slice;
#   restriction = a membership record | null.
# The free dimensions are def.dims minus base; a slice speaks FREE coordinates only, and induced edges
# are computed by reconstructing full coordinates (base ∪ free), taking the full product's adjacency,
# and filtering back to the slice — the mathematically induced sub-product.
#
# THEORY. Kahn 1974 (demand-driven structure, inherited via gen-graph's accessor convention): every
# accessor forces only what a traversal visits. cellId codec = builtins.toJSON of the ordered factor
# node ids — canonical, injective on each factor's id domain (the codec precondition), and free of
# separator-injection hazards.
{
  prelude,
  adjacency,
  factor,
  membership,
  show,
}:
let
  inherit (prelude)
    map
    filter
    elem
    elemAt
    length
    foldl'
    concatMap
    listToAttrs
    attrNames
    imap0
    all
    unique
    range
    head
    tail
    concatStringsSep
    ;
  inherit (builtins)
    toJSON
    fromJSON
    ;
  inherit (adjacency) targetsFor;
  inherit (factor)
    entryAt
    canonicalEntry
    notANode
    refuseNotANode
    ;
  inherit (membership) isMember enumerationOf;

  inherit (show) renderEntry;

  # `enumeration` is REQUIRED and never defaulted. The member set does not depend on `base`, so every
  # view over one (def, restriction) shares it — but a defaulted `enumeration ? enumerationOf def
  # restriction` would let a constructor that already holds the value silently re-derive it, which is
  # the whole cost this argument exists to remove. Requiring it makes "which member set is this
  # view's" a question every constructor answers rather than one it can forget, and a constructor
  # added later cannot evaluate without answering it.
  mkView =
    {
      def,
      base ? { },
      restriction ? null,
      enumeration,
    }:
    let
      allDims = def.dims;
      baseDims = attrNames base;
      freeDims = filter (d: !(builtins.hasAttr d base)) allDims;
      freeFactors = listToAttrs (
        map (d: {
          name = d;
          value = def.factorsByDim.${d};
        }) freeDims
      );

      keyOf = d: entry: (def.factorsByDim.${d}).key entry;
      baseKeyAt = d: keyOf d base.${d};

      # ── free-coordinate codec ──
      cellOfFree = coords: toJSON (map (d: keyOf d coords.${d}) freeDims);
      coordsOfFree =
        cellId:
        let
          keys = fromJSON cellId;
        in
        listToAttrs (
          imap0 (i: d: {
            name = d;
            value = entryAt def.factorsByDim.${d} (elemAt keys i);
          }) freeDims
        );

      # Reconstruct the full key vector (over allDims) from a free cellId, threading `base`.
      fullKeysOf =
        freeCellId:
        let
          fk = fromJSON freeCellId;
          byDim = listToAttrs (
            imap0 (i: d: {
              name = d;
              value = elemAt fk i;
            }) freeDims
          );
        in
        map (d: if builtins.hasAttr d base then baseKeyAt d else byDim.${d}) allDims;

      dimPos = listToAttrs (
        imap0 (i: d: {
          name = d;
          value = i;
        }) allDims
      );

      fullCoordsOfKeys =
        fullKeys:
        listToAttrs (
          imap0 (i: d: {
            name = d;
            value = entryAt def.factorsByDim.${d} (elemAt fullKeys i);
          }) allDims
        );

      freeCellIdOfKeys = fullKeys: toJSON (map (d: elemAt fullKeys dimPos.${d}) freeDims);

      # ── induced edges ──
      edges =
        freeCellId:
        let
          fullKeys = fullKeysOf freeCellId;
          rawTargets = targetsFor def.kind fullKeys def.factorsList;
          keep =
            t:
            all (d: elemAt t dimPos.${d} == baseKeyAt d) baseDims
            && (restriction == null || isMember def restriction (fullCoordsOfKeys t));
        in
        unique (map freeCellIdOfKeys (filter keep rawTargets));

      nodeData = freeCellId: coordsOfFree freeCellId;
      parent = _cellId: null;

      # ── enumeration ──
      # For a slice we keep only the shared members that extend `base`, then project to free coords;
      # the underlying enumeration already dedups (strategies 1/2) and yields distinct full coords, so
      # no further dedup is required.
      #
      # A slice is a FIBER of a projection, so the first base dim is answered by one bucket lookup
      # rather than by scanning the member set, and only the remaining base dims stay a filter — over
      # that bucket, not over everything. `fibersByDim`'s domain is `def.dims`, and every base dim was
      # validated FREE before it entered `base`, so the dim lookup is total; a base coordinate with no
      # member has no bucket and `or [ ]` yields the empty slice, which is what filtering would have
      # returned. `builtins.groupBy` preserves member-set order within a bucket.
      cellsList =
        let
          d0 = head baseDims;
          narrowed =
            if baseDims == [ ] then
              enumeration.members
            else
              enumeration.fibersByDim.${d0}.${toJSON (baseKeyAt d0)} or [ ];
          rest = if baseDims == [ ] then [ ] else tail baseDims;
          extending = filter (c: all (d: keyOf d c.${d} == baseKeyAt d) rest) narrowed;
        in
        map (
          c:
          listToAttrs (
            map (d: {
              name = d;
              value = c.${d};
            }) freeDims
          )
        ) extending;

      nodes = map cellOfFree cellsList;

      product = {
        inherit (def) kind;
        dims = freeDims;
        factors = freeFactors;
        cellOf = cellOfFree;
        coordsOf = coordsOfFree;
        inherit base;
        inherit restriction;
        inherit def enumeration;
      };
    in
    {
      inherit
        edges
        parent
        nodes
        nodeData
        product
        ;
      # This view's members in free coordinates, in `nodes` order; read by `cells`. Kept under its
      # `__` name (R12, stated contract; AGENTS.md `<pgraph>`) until the grammar names it: R8
      # retires "cell" for a node, and its table's replacement, `nodes`, is already this record's.
      __cells = cellsList;
    };

  showCoords =
    def: coords:
    concatStringsSep ", " (
      map (d: "${d}=${renderEntry def.factorsByDim.${d} coords.${d}}") (attrNames coords)
    );

  # Validated addressing (public `cell`), read off the declared `product` field only. The product
  # is the subject, so it comes last (P2, R7): `cell coords pg`.
  cell =
    coords: pg:
    let
      inherit (pg.product) def base restriction;
      freeDims = pg.product.dims;
      declaredMsg = "declared (free) dims: ${concatStringsSep ", " freeDims}";
      ks = attrNames coords;
      unknown = filter (d: !(elem d freeDims)) ks;
      missing = filter (d: !(builtins.hasAttr d coords)) freeDims;
      badNode = filter (d: notANode def.factorsByDim.${d} coords.${d}) freeDims;
    in
    if unknown != [ ] then
      let
        d = head unknown;
        fixedNote = if builtins.hasAttr d base then " (dimension '${d}' is fixed in this slice)" else "";
      in
      throw "gen-product: unknown-dim '${d}'${fixedNote} — ${declaredMsg}"
    else if missing != [ ] then
      throw "gen-product: missing-dim — cell requires coordinates for: ${concatStringsSep ", " missing}"
    else if badNode != [ ] then
      refuseNotANode "" def (head badNode) coords
    # The test reads the factors' own entries, fixed coordinates included, as `edges` does: a caller's
    # record names a node, and its other fields never decide membership.
    else if
      restriction != null
      && !(isMember def restriction (
        builtins.mapAttrs (d: canonicalEntry def.factorsByDim.${d}) (base // coords)
      ))
    then
      throw "gen-product: not-a-member — ${
        showCoords def (base // coords)
      } is outside this restricted product"
    else
      pg.product.cellOf coords;

  # Slice a pgraph: fix a subset of its FREE dimensions. Validates that each named dim is free
  # (naming a fixed dim is an unknown-dim error) and that each fixed coordinate is a node of its own
  # factor (the same pointwise `notANode` door as `cell`, so a stale coordinate is refused by name
  # rather than read as an empty fiber); base accumulates so slices compose, and a composed slice
  # checks only the coordinates it adds, the parent's having passed at its own construction.
  sliceView =
    pg: partialCoords:
    let
      inherit (pg.product)
        def
        base
        restriction
        enumeration
        ;
      freeDims = pg.product.dims;
      unknown = filter (d: !(elem d freeDims)) (attrNames partialCoords);
      badNode = filter (
        d: builtins.hasAttr d partialCoords && notANode def.factorsByDim.${d} partialCoords.${d}
      ) freeDims;
    in
    if unknown != [ ] then
      let
        d = head unknown;
        fixedNote = if builtins.hasAttr d base then " (dimension '${d}' is fixed in this slice)" else "";
      in
      throw "gen-product: unknown-dim '${d}'${fixedNote} — declared (free) dims: ${concatStringsSep ", " freeDims}"
    else if badNode != [ ] then
      refuseNotANode "" def (head badNode) partialCoords
    else
      mkView {
        inherit def restriction;
        base = base // partialCoords;
        # `def` and `restriction` are carried through UNCHANGED, which is exactly the hypothesis
        # under which the parent's member set is this slice's — satisfied by the expression itself
        # rather than by a claim about it. Slicing is the only constructor that may thread it.
        inherit enumeration;
      };
in
{
  inherit
    mkView
    sliceView
    cell
    enumerationOf
    ;
}
