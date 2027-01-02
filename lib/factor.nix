# gen-product — lib/factor.nix : factor-spec normalization.
#
# A product constructor takes FACTOR SPECS, not bare graphs, because dimensions are named and
# coordinates are registry entries (the identity law: public inputs carry gen-schema identity,
# never "kind:name" strings). A factor spec is
#
#   { dim; graph; key ? (entry: entry.id_hash); entryOf ? graph.nodeData; }
#
# `key` maps a public coordinate value (a registry entry) to the factor graph's node id (an internal
# key); `entryOf` is its inverse. The default assumes gen-schema instances keyed by `id_hash`.
#
# Absence is a VALUE, never a `throw`:
#   - Under the default `key`, a non-attrset or an attrset without `id_hash` is not a node.
#   - From `entryOf` (or `graph.nodeData` when `entryOf` is defaulted), `null` (or, under the
#     default `key`, an attrset without `id_hash` such as `gen-graph`'s total `{ }` fallback)
#     signals that the node id is absent.
#   - Any `throw` inside `key`, `entryOf`, `graph.nodeData`, or a coordinate's `id_hash` is a real
#     evaluation error and propagates unmasked (`resolveNode` uses no `tryEval`).
#
# A caller deliberately supplying `key = id: id; entryOf = id: id;` chooses an identity codec:
# round-trip always succeeds, so `notANode` cannot prove membership (caller-chosen boundary). For
# pointwise membership validation without enumerating `graph.nodes`, supply an `entryOf` that looks
# up the domain pointwise and returns `null` when absent (e.g. `id: entries.${id} or null`).
{ prelude, show }:
let
  inherit (prelude)
    imap0
    map
    elem
    head
    tail
    ;
  inherit (builtins) toString;
  inherit (show) renderEntry;

  # Callable is what Nix can apply: gen-prelude `isApplicable`, the fuelled `__functor` walk;
  # and a refusal names the value's kind as gen-prelude renders it.
  callable = prelude.isApplicable;

  # THE FACTOR-SPEC DOORS (ADR-0025 item 1). A codec failure gen-product can decide
  # is refused by name; one it cannot is the caller's contract (README, "Factor-spec contract").
  #  - Under the default `key`, `resolveNode` checks `isAttrs entry && entry ? id_hash` structurally
  #    without forcing `entry.id_hash`: a missing `id_hash` or non-attrset becomes `not-a-node`,
  #    while an error inside a present `entry.id_hash` propagates with its own message.
  #  - `key` / `entryOf` must be callable, and `entryOf` must not have a set pattern: it takes a
  #    node id, a scalar (gen-graph's `nodeKey` refuses sets), and a set pattern accepts only a set.
  #    The pattern is read where the node id meets it, by gen-prelude's `applicablePatternOf`
  #    and asked only after `callable` holds, since outside that domain the read
  #    aborts; so `{ ... }:`, `{ }:` and a functor (nested or not) whose reached function
  #    destructures are refused as `{ a }:` is. The guard reads only
  #    `kind`, which the reader decides from the applied lambda, so a functor's `__functionArgs` is
  #    not read here; a rendering the reader cannot parse meets `gen-prelude.patternOf:`'s own
  #    named refusal. The reader holds gen's one
  #    `builtins.toXML` parse; this library calls `toXML` nowhere.
  # These two are thunks inside the normalized factor; `checkFactors` forces them at construction.
  normalizeFactor =
    idx: spec:
    if !(builtins.isAttrs spec) then
      throw "gen-product: malformed-factor — factor at index ${toString idx} is ${builtins.typeOf spec}, expected factor spec { dim; graph; ... }"
    else if !(spec ? graph) then
      if !(spec ? dim) && (spec ? edges || spec ? nodes) then
        throw "gen-product: malformed-factor — factor at index ${toString idx} looks like a bare accessor-graph (missing 'graph' and 'dim'); wrap it as { dim = \"…\"; graph = g; key = id: id; entryOf = id: id; } (note: the identity codec cannot tell a node from a non-node)"
      else
        throw "gen-product: malformed-factor — factor at index ${toString idx} is missing required field 'graph'"
    else if !(spec ? dim) then
      throw "gen-product: malformed-factor — factor at index ${toString idx} is missing required field 'dim'"
    else if !(builtins.isString spec.dim) then
      throw "gen-product: malformed-factor — factor at index ${toString idx}: 'dim' is ${builtins.typeOf spec.dim}, expected a string"
    else
      let
        where = "dim '${spec.dim}'";
        fn =
          name: f:
          if callable f then
            f
          else
            throw "gen-product: malformed-factor — ${where}: `${name}` is ${prelude.applicableKindOf f}, not a function";
        defaultKey = if spec ? key then spec.defaultKey or false else true;
        entryOf = fn "entryOf" (spec.entryOf or spec.graph.nodeData);
      in
      {
        inherit (spec) dim graph;
        inherit defaultKey;
        key = fn "key" (
          spec.key or (
            entry:
            if builtins.isAttrs entry && entry ? id_hash then
              entry.id_hash
            else
              throw "gen-product: not-a-node in ${where} — the default key reads `id_hash`, and the coordinate is ${
                if builtins.isAttrs entry then "an attrset without it" else "a ${builtins.typeOf entry}"
              }"
          )
        );
        entryOf =
          if (prelude.applicablePatternOf entryOf).kind == "set" then
            throw "gen-product: malformed-factor — ${where}: `entryOf` takes a node id (a scalar), which a pattern formal cannot accept"
          else
            entryOf;
      };

  # A coordinate resolved through its factor: `{ entry; }`, the factor's own record for the node, or
  # `null` when the coordinate is not a node. Pointwise (reconciled with Kahn 1974
  # demand-driven laziness): never scans a factor's `nodes` list, and uses no `tryEval`.
  #   - Under the default `key`, a non-attrset or an attrset without `id_hash` is absent (`null`);
  #     when `id_hash` is present, its value is evaluated directly so real errors propagate.
  #   - From `entryOf`, `null` (or, under the default `key`, a value without `id_hash`, such as
  #     `gen-graph`'s `{ }`) is absent (`null`); a round-trip key mismatch is also absent (`null`).
  #   - Any `throw` in `key`, `entryOf`, `graph.nodeData`, or a demanded `id_hash` surfaces verbatim.
  # Vacuous on the identity codec (round-trip always holds), where non-nodes surface downstream.
  #
  # The RESULT DOOR: a `key` that returns is a claim that its value is a node id, so a value that is
  # never one is a malformed factor, refused by name. The shape is gen-graph's `nodeKey`
  # (`lib/key.nix`): set, list, function and null are refused, every scalar is kept (which scalars
  # are node ids is a separate ruling, not this door's).
  resolveNode =
    f: entry:
    if f.defaultKey && !(builtins.isAttrs entry && entry ? id_hash) then
      null
    else
      let
        v = if f.defaultKey then entry.id_hash else f.key entry;
      in
      if builtins.isAttrs v || builtins.isList v || builtins.isFunction v || v == null then
        throw "gen-product: malformed-factor — dim '${f.dim}': `key` returned a ${builtins.typeOf v}, not a node id (a scalar)"
      else
        let
          e = f.entryOf v;
        in
        if e == null then
          null
        else if f.defaultKey then
          if builtins.isAttrs e && e ? id_hash && e.id_hash == v then { entry = e; } else null
        else if f.key e == v then
          { entry = e; }
        else
          null;

  notANode = f: entry: resolveNode f entry == null;

  # Resolve a node id through a factor's `entryOf`, refusing `null` (absence) by name so no
  # enumeration, decoding, or projection path ever serves `null` as a node entry.
  entryAt =
    f: id:
    let
      e = f.entryOf id;
    in
    if e == null then throw "gen-product: not-a-node in dim '${f.dim}' — ${builtins.toJSON id}" else e;

  # The factor's own record for a coordinate already known to be a node.
  canonicalEntry = f: entry: entryAt f (f.key entry);

  # The ONE not-a-node refusal, shared by addressing, slicing and membership rows: `d` is the first
  # dim, in declared order, whose coordinate in `coords` `notANode` rejects; `where` is "" or a suffix
  # locating the record.
  refuseNotANode =
    where: def: d: coords:
    throw "gen-product: not-a-node in dim '${d}' — ${
      renderEntry def.factorsByDim.${d} coords.${d}
    }${where}";

  normalizeFactors = factors: imap0 normalizeFactor factors;

  # Force each normalized factor's `key` and `entryOf` to WHNF (the shape doors above) and return
  # `k`. Never forces `nodes`, so construction stays lazy in the factor graphs.
  checkFactors =
    factors: k:
    builtins.seq (builtins.foldl' (a: f: builtins.seq f.key (builtins.seq f.entryOf a)) null factors) k;

  # The first element of `xs` that repeats an earlier one (structural ==), else null. The ONE
  # definition behind both dimension-name refusals: `productN`'s duplicate-dim and
  # `linearizeByDimOrder`'s duplicate-dim-order. gen-prelude exports no equivalent.
  firstDuplicate =
    xs:
    let
      go =
        seen: rest:
        if rest == [ ] then
          null
        else if elem (head rest) seen then
          head rest
        else
          go (seen ++ [ (head rest) ]) (tail rest);
    in
    go [ ] xs;
in
{
  inherit
    normalizeFactor
    normalizeFactors
    checkFactors
    resolveNode
    notANode
    entryAt
    canonicalEntry
    refuseNotANode
    firstDuplicate
    ;
}
