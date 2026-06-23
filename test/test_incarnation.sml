(* test_incarnation.sml -- refutation: incarnation numbers protect a live node.

   SWIM orders updates about a node by incarnation first, then status severity.
   A live node that is (falsely) suspected must be able to clear its name: when
   it learns of the suspicion it bumps its own incarnation and re-announces
   itself Alive. Because that announcement carries a strictly higher
   incarnation, it overrides the stale Suspect rumour as it spreads -- a stale
   lower-incarnation rumour can never override a newer one.

   We exercise this directly: plant a false suspicion of a LIVE node with
   `inject`, run rounds, and assert (a) the suspected node's incarnation has
   been bumped above 0, (b) it ends up Alive again in every live view, and
   (c) the cluster reconverges on all-alive. We also pin the merge-ordering
   contract: a higher incarnation always wins, and a Dead verdict is not
   resurrected by a stale Alive at a lower-or-equal incarnation. *)

structure IncarnationTests =
struct
  open Support
  structure G = Gossip

  val nodes = 5

  fun run () =
    let
      val () = Harness.section "incarnation: a live node refutes a false suspicion"
      val c0 = G.make { nodes = nodes, seed = 0w7, suspectTimeout = 4 }
      (* node 0 falsely suspects node 1 (which is actually alive) at tick 0 *)
      val cInj = G.inject c0 0 1 0
      val () = checkStatus "injected: node 0 sees node 1 as Suspect"
                 (G.Suspect, G.statusInView cInj 0 1)
      val () = Harness.checkInt "injected suspicion at incarnation 0"
                 (0, G.incarnationInView cInj 0 1)

      val c = steps cInj 1 30

      val () = Harness.checkBool "node 1's incarnation bumped above 0 (refuted)"
                 (true, G.incarnationInView c 1 1 > 0)

      val node1Alive =
        List.all (fn i => G.statusInView c i 1 = G.Alive)
          (List.tabulate (nodes, fn i => i))
      val () = Harness.checkBool "node 1 is Alive in every view after refutation"
                 (true, node1Alive)

      (* the higher incarnation propagated everywhere, not just node 1's row *)
      val incHigh =
        List.all (fn i => G.incarnationInView c i 1 = G.incarnationInView c 1 1)
          (List.tabulate (nodes, fn i => i))
      val () = Harness.checkBool "refuted incarnation propagated to all views"
                 (true, incHigh)

      val () = Harness.checkBool "cluster reconverged on all-alive"
                 (true, G.converged c)

      val () = Harness.section "incarnation: a stale Alive cannot resurrect a Dead node"
      (* kill node 2; let the Dead verdict spread, then confirm the original
         all-Alive-at-incarnation-0 entries never override it. *)
      val ck = G.kill (G.make { nodes = nodes, seed = 0w7, suspectTimeout = 2 }) 2
      val cd = steps ck 0 40
      val () = checkStatus "killed node 2 settles Dead everywhere"
                 (G.Dead,
                  case G.agreedStatus cd 2 of SOME s => s | NONE => G.Alive)
      (* running more rounds (full of inc-0 Alive rumours about live nodes) must
         not flip the Dead verdict back to Alive *)
      val cd2 = steps cd 40 20
      val () = checkStatus "node 2 stays Dead under continued gossip"
                 (G.Dead,
                  case G.agreedStatus cd2 2 of SOME s => s | NONE => G.Alive)
    in
      ()
    end
end
