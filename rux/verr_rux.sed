# verr_rux.sed: the verifier messages of a .rux input in Rux terms, run after the ruxc steps that
# drop node numbers, map slots to region names and name the capabilities. One rule per kind; a
# region the source does not declare keeps its slot number out of the message.
s/^verify error: ImmutableArenaMutation\(\w*\)$/verify error: an arena is written but is immutable/
s/^verify error: ElementTypeMismatch \{ expected: ([^,]*), actual: ([^ ]*) \}$/verify error: a value of type \2 is used where type \1 is expected/
s/^verify error: FfiAliasingViolation \{ region ([^ ]*) \}$/verify error: an FFI call passes region \1 twice/
s/^verify error: FfiAliasingViolation \{ slot: [0-9]+ \}$/verify error: an FFI call passes the same buffer twice/
s/^verify error: FfiInTaskWorker \{ func_id: ([0-9]+) \}$/verify error: an FFI call is not allowed in a task worker (function \1)/
s/^verify error: InvalidChanDecl \{ .*, reason: "(.*)" \}$/verify error: channel declaration: \1/
s/^verify error: InvalidConstDataTable \{ reason: "(.*)" \}$/verify error: constant data table: \1/
s/^verify error: InvalidControlFlow\("(.*)"\)$/verify error: invalid control flow: \1/
s/^verify error: InvalidExportMetadata \{ reason: "(.*)" \}$/verify error: export metadata: \1/
s/^verify error: InvalidFfiUse\("(.*)"\)$/verify error: invalid FFI use: \1/
s/^verify error: InvalidFuncProofBase \{ func_id: ([0-9]+), reason: "(.*)" \}$/verify error: function \1 proof base: \2/
s/^verify error: InvalidFuncSig \{ func_id: ([0-9]+), reason: "(the (calls|frames of the calls) may .*)" \}$/verify error: function \1: \2/
s/^verify error: InvalidFuncSig \{ func_id: ([0-9]+), reason: "(.*)" \}$/verify error: function \1 signature: \2/
s/^verify error: InvalidLinkMetadata \{ reason: "(.*)" \}$/verify error: link metadata: \1/
s/^verify error: InvalidOutputNode\(\w*\)$/verify error: the function output is not a value/
s/^verify error: InvalidRegionDecl \{ .*, reason: "(.*)" \}$/verify error: region declaration: \1/
s/^verify error: InvalidRegionEffect \{ func_id: ([0-9]+), reason: "(.*)" \}$/verify error: function \1 region effect: \2/
s/^verify error: LoopTypestateInvariantViolation \{ .* \}$/verify error: a loop changes the lease state of a region between iterations/
s/^verify error: MissingArenaToken\(\w*\)$/verify error: an arena is used without its token/
s/^verify error: MissingRefinementProof$/verify error: an index into a region has no bound proof/
s/^verify error: MutationUnderLiveLease \{ region ([^ ]*) \}$/verify error: region \1 is written while it is leased/
s/^verify error: MutationUnderLiveLease \{ slot: [0-9]+ \}$/verify error: a region is written while it is leased/
s/^verify error: NonTopologicalEdge \{ input_node: [0-9]+ \}$/verify error: an operand is used before it is defined/
s/^verify error: ProofTargetArenaMismatch \{ .* \}$/verify error: a proof is about a different arena/
s/^verify error: ProofWitnessMismatch \{ .* \}$/verify error: a proof witness does not match its index/
s/^verify error: RegionOutsideFootprint \{ region ([^ ]*) \}$/verify error: region \1 is used outside the footprint of its function/
s/^verify error: RegionOutsideFootprint \{ slot: [0-9]+ \}$/verify error: a region is used outside the footprint of its function/
s/^verify error: RegionTypestateMismatch \{ .* \}$/verify error: a region is in the wrong owned or leased state/
s/^verify error: ScopedValueEscaped \{ .* \}$/verify error: a value from a block is used after the block ends/
s/^verify error: StaleOrConsumedToken \{ .* \}$/verify error: an arena token is stale or was already used/
s/^verify error: TokenVersionOverflow\(\w*\)$/verify error: an arena token version overflows/
s/^verify error: UninitializedLocalRead \{ .* \}$/verify error: a local variable is read before it is set/
s/^verify error: UnknownArena\(\w*\)$/verify error: unknown arena/
s/^verify error: UnknownBrTable\(\w*\)$/verify error: unknown branch table/
s/^verify error: UnknownCallTable\(\w*\)$/verify error: unknown call table/
s/^verify error: UnknownChannel\(\w*\)$/verify error: unknown channel/
s/^verify error: UnknownConstDataSeg\(\w*\)$/verify error: unknown constant data segment/
s/^verify error: UnknownFfiImport\(\w*\)$/verify error: unknown FFI import/
s/^verify error: UnknownRegion\(\w*\)$/verify error: unknown region/
s/^verify error: UnknownFunction\(([0-9]+)\).*$/verify error: unknown function (function \1)/
s/^verify error: UnresolvedImport \{ kind: ([A-Za-z]+), local_id: [0-9]+, name: (".*") \}$/verify error: \1 import \2 is not resolved/
s/^verify error: UseOfMovedRegion \{ .* \}$/verify error: a region is used after it was moved/
s/^verify error: CalleeFootprintExceedsCaller \{ .* \}$/verify error: a called function uses regions the caller does not have/
s/^verify error: ShapeMismatch \{ left: ([^,]*), right: ([^ ]*) \}$/verify error: operands have different shapes: \1 and \2/
s/Column\(([0-9]+)\)/a column of \1 elements/g
