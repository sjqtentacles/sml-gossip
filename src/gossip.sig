(* gossip.sig

   A SWIM-style epidemic membership + failure-detection protocol, modelled as a
   pure, deterministic state machine over a simulated cluster of nodes, layered
   on top of the vendored `sml-prng` library for ALL randomness.

   SWIM (Scalable Weakly-consistent Infection-style process group Membership)
   combines two pieces:

     1. Failure detection. Each round, every (live) node picks a random peer and
        "probes" it. A peer that does not respond (because it has actually
        failed in the simulation) is marked `Suspect`. A node that stays
        `Suspect` for longer than a configured timeout is declared `Dead`.

     2. Epidemic dissemination. Membership updates (a node became Suspect, Dead,
        or refuted a suspicion by bumping its incarnation) ride along on the
        probe traffic and spread infection-style: when two nodes interact, they
        merge each other's membership tables, so an update started at one node
        reaches the whole cluster in a logarithmic number of rounds.

   Determinism and purity. There is no FFI, no IO, no wall-clock, and NO ambient
   randomness. Every random choice (which peer a node probes) is drawn from a
   seeded `sml-prng` generator whose state is threaded through the `cluster`
   value, so a given `{nodes, seed}` plus a given sequence of `step`/`kill`
   calls always produces the EXACT same simulation trace, byte-for-byte, on both
   MLton and Poly/ML. Time is not read from a clock: each `step` is told the
   logical tick `t` at which the round happens, and suspicion timeouts are
   measured in those ticks.

   Membership and incarnation numbers. Each node carries an *incarnation* number
   (a monotonically increasing `int`, SWIM's refutation counter). Updates about a
   node are ordered first by incarnation, then by status severity
   (Alive < Suspect < Dead). A higher incarnation always wins; at equal
   incarnation a more-severe status wins. When a live node learns it is being
   suspected, it *refutes* by incrementing its own incarnation and re-announcing
   itself `Alive`, which (being a higher incarnation) overrides the stale
   suspicion as it spreads. This is what stops a stale `Alive` rumour from
   resurrecting a node that a newer `Suspect`/`Dead` rumour has already
   condemned. *)

signature GOSSIP =
sig
  (* The simulated cluster: every node's local membership view, the actual
     liveness of each node, the suspicion clocks, and the threaded PRNG state.
     A `cluster` is an immutable value; the protocol transitions return a new
     one. *)
  type cluster

  (* A node's status in some other node's membership view. Ordered by
     increasing severity: Alive < Suspect < Dead. *)
  datatype status = Alive | Suspect | Dead

  (* `make {nodes, seed, suspectTimeout}` builds a cluster of `nodes` nodes,
     identified by the ints 0 .. nodes-1, all actually alive and each one's view
     holding every node as `Alive` at incarnation 0. `seed` initialises the
     shared PRNG. `suspectTimeout` is the number of logical ticks a node may
     remain `Suspect` in a view before that view ages it out to `Dead`.
     Requires `nodes >= 0` and `suspectTimeout >= 0`. *)
  val make : { nodes : int, seed : Word64.word, suspectTimeout : int }
             -> cluster

  (* Number of nodes in the cluster (the value passed to `make`). *)
  val size : cluster -> int

  (* `step c t` advances the protocol by one round at logical tick `t`: every
     node that is actually alive picks a random peer (via the threaded PRNG) and
     probes it; an unresponsive (actually-failed) peer is recorded `Suspect`
     with the tick it was first suspected; the two interacting nodes exchange
     and merge membership tables (epidemic dissemination); a live node that sees
     itself suspected refutes by bumping its incarnation, and its partner in that
     exchange hears the refutation at once; and any node that has been `Suspect`
     in a live node's view for more than `suspectTimeout` ticks is aged out to
     `Dead`. Returns the new cluster (PRNG state advanced). *)
  val step : cluster -> int -> cluster

  (* `kill c i` marks node `i` as actually failed in the simulation: from now on
     it stops responding to probes and stops participating in rounds. Its peers
     will discover this through the failure detector over subsequent `step`s.
     A no-op if `i` is out of range or already failed. Does not touch the PRNG. *)
  val kill : cluster -> int -> cluster

  (* `inject c i j t` deterministically plants a suspicion: node `i` records
     node `j` as `Suspect` (stamped at logical tick `t`) in `i`'s own view, at
     `j`'s current incarnation -- exactly as if `i`'s probe to `j` had timed
     out. Used to model a false positive: if `j` is in fact alive, a subsequent
     `step` lets `j` learn of the suspicion and *refute* it by bumping its
     incarnation, demonstrating that a stale rumour cannot condemn a live node.
     A no-op if `i` or `j` is out of range. Does not touch the PRNG. *)
  val inject : cluster -> int -> int -> int -> cluster

  (* Whether node `i` is actually alive in the simulation (NOT a view of it).
     `false` for an out-of-range `i`. *)
  val isAlive : cluster -> int -> bool

  (* `membershipOf c i` is node `i`'s local view of the whole cluster: a list of
     `(nodeId, status)` pairs, one per node, sorted by ascending `nodeId`. For
     an out-of-range `i` the list is empty. *)
  val membershipOf : cluster -> int -> (int * status) list

  (* `statusInView c i j` is node `i`'s opinion of node `j` (the status only).
     `Dead` for out-of-range ids. *)
  val statusInView : cluster -> int -> int -> status

  (* `incarnationInView c i j` is the incarnation number node `i` last heard for
     node `j` (0 for out-of-range ids). *)
  val incarnationInView : cluster -> int -> int -> int

  (* Whether the cluster has converged: every actually-alive node's view agrees
     on the status of every node (Dead nodes need not agree with each other,
     since a dead node no longer updates its view). An empty or single-live-node
     cluster is trivially converged. *)
  val converged : cluster -> bool

  (* `agreedStatus c j` is the status that ALL live nodes assign to `j` when they
     agree, or `NONE` if live nodes currently disagree about `j` (or there are
     no live nodes). Useful for asserting "everyone marks j Dead". *)
  val agreedStatus : cluster -> int -> status option

  (* A printable name for a status ("Alive" / "Suspect" / "Dead"). *)
  val statusToString : status -> string
end
