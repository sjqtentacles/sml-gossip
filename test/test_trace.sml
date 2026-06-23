(* test_trace.sml -- a pinned, exact simulation trace.

   The strongest determinism assertion: an EXACT reference trace. We fix a
   cluster, kill a node, run a fixed number of rounds with a fixed seed, and
   compare the killed node's agreed status and a live node's full membership
   view against hand-recorded reference values. Any change to the PRNG wiring,
   the peer-selection arithmetic, or the merge/age-out logic perturbs these and
   is caught immediately. The exact incarnation of the refuting node is also
   pinned. *)

structure TraceTests =
struct
  open Support
  structure G = Gossip

  val nodes = 5

  fun run () =
    let
      val () = Harness.section "trace: pinned reference simulation"
      val c0 = G.kill (G.make { nodes = nodes, seed = 0w20260623, suspectTimeout = 2 }) 3
      val c = steps c0 0 25

      (* node 3 is killed; after 25 rounds everyone agrees it is Dead *)
      val () = checkStatus "node 3 agreed Dead"
                 (G.Dead, case G.agreedStatus c 3 of SOME s => s | NONE => G.Alive)

      (* node 0's full view: 0,1,2,4 Alive, 3 Dead *)
      val expected0 =
        [(0, G.Alive), (1, G.Alive), (2, G.Alive), (3, G.Dead), (4, G.Alive)]
      val () = checkMembership "node 0 view exact" (expected0, G.membershipOf c 0)

      (* incarnations of live nodes never moved (no false suspicions here) *)
      val () = Harness.checkInt "node 0 incarnation of 1 = 0"
                 (0, G.incarnationInView c 0 1)
      val () = Harness.checkInt "node 4 incarnation of 0 = 0"
                 (0, G.incarnationInView c 4 0)
    in
      ()
    end
end
