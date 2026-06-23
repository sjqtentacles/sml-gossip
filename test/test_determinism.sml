(* test_determinism.sml -- the same seed reproduces the EXACT same trace.

   The defining property of the simulator: all randomness flows from the seeded
   PRNG threaded through the cluster, so two independent runs built from the
   same `{nodes, seed, suspectTimeout}` and driven by the same `kill`/`step`
   sequence must be byte-for-byte identical. We compare the FULL membership
   table (every node's view of every node) after every round, and we also show
   that a DIFFERENT seed produces a genuinely different intermediate trace (so
   the equality above is meaningful, not vacuous). *)

structure DeterminismTests =
struct
  open Support
  structure G = Gossip

  val nodes = 6

  fun mkSeed s = G.kill (G.make { nodes = nodes, seed = s, suspectTimeout = 2 }) 3

  (* full table snapshot: list of every node's membership view *)
  fun snapshot c =
    List.map (fn i => G.membershipOf c i) (List.tabulate (nodes, fn i => i))

  (* the snapshot after each of `k` rounds, as a list *)
  fun trace c0 k =
    let
      fun go (c, t, n, acc) =
        if n = 0 then List.rev acc
        else let val c' = G.step c t
             in go (c', t + 1, n - 1, snapshot c' :: acc) end
    in
      go (c0, 0, k, [])
    end

  fun run () =
    let
      val () = Harness.section "determinism: identical seed -> identical trace"
      val tr1 = trace (mkSeed 0w42) 50
      val tr2 = trace (mkSeed 0w42) 50
      val () = Harness.checkBool "two same-seed runs: full traces identical"
                 (true, tr1 = tr2)
      val () = Harness.checkBool "final snapshots identical"
                 (true, List.last tr1 = List.last tr2)

      val () = Harness.section "determinism: different seed -> different trace"
      val trA = trace (mkSeed 0w1) 50
      val trB = trace (mkSeed 0w2) 50
      (* The final converged states agree (both end Dead-agreed on node 3), but
         the *path* there differs, so some intermediate snapshot must differ. *)
      val () = Harness.checkBool "different seeds diverge somewhere in the trace"
                 (true, trA <> trB)
    in
      ()
    end
end
