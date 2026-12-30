(* test_failure.sml -- a killed node is detected and epidemically marked Dead.

   We kill one node, then run rounds. The failure detector first marks the dead
   node `Suspect` wherever a probe to it fails, then the suspicion ages out to
   `Dead`, and epidemic dissemination carries the `Dead` verdict to every live
   node. Within a bounded number of rounds ALL live nodes agree the killed node
   is `Dead`, while every *live* node is still seen as `Alive`. *)

structure FailureTests =
struct
  open Support
  structure G = Gossip

  val nodes = 6
  val victim = 2
  fun mk () = G.make { nodes = nodes, seed = 0w999, suspectTimeout = 2 }

  val liveIds =
    List.filter (fn i => i <> victim) (List.tabulate (nodes, fn i => i))

  fun run () =
    let
      val () = Harness.section "failure: killed node propagates to Dead"
      val c0 = G.kill (mk ()) victim
      val () = Harness.checkBool "victim no longer actually alive"
                 (false, G.isAlive c0 victim)
      val () = Harness.checkBool "other node still actually alive"
                 (true, G.isAlive c0 0)

      (* run enough rounds for detection + dissemination *)
      val c = steps c0 0 60

      val () = checkStatus "all live nodes agree victim is Dead"
                 (G.Dead,
                  case G.agreedStatus c victim of SOME s => s | NONE => G.Alive)

      (* every live node, in its own view, marks the victim Dead *)
      val victimDeadEverywhere =
        List.all (fn i => G.statusInView c i victim = G.Dead) liveIds
      val () = Harness.checkBool "victim Dead in every live node's view"
                 (true, victimDeadEverywhere)

      (* and every live node is still Alive in every live node's view *)
      val liveStillAlive =
        List.all
          (fn i => List.all (fn j => G.statusInView c i j = G.Alive) liveIds)
          liveIds
      val () = Harness.checkBool "live nodes still Alive everywhere"
                 (true, liveStillAlive)

      val () = Harness.checkBool "cluster converged after dissemination"
                 (true, G.converged c)

      val () = Harness.section "failure: detection is bounded"
      (* assert the verdict is reached well within the round budget: snapshot a
         smaller prefix and confirm it is already Dead-agreed by then. The exact
         round count is pinned in test_trace. *)
      val cEarly = steps c0 0 30
      val () = checkStatus "victim Dead-agreed within 30 rounds"
                 (G.Dead,
                  case G.agreedStatus cEarly victim of
                    SOME s => s | NONE => G.Alive)

      (* a killed node takes no part in rounds, so its own view stays as it was,
         suspicion clocks included; a live node's suspicion still ages out *)
      val () = Harness.section "failure: a killed node's view is frozen"
      val susp = G.inject (G.make { nodes = 3, seed = 0w1, suspectTimeout = 0 }) 0 1 0
      val frozen = steps (G.kill susp 0) 5 10
      val () = checkStatus "killed node 0 still holds node 1 Suspect"
                 (G.Suspect, G.statusInView frozen 0 1)
      val () = checkMembership "killed node 0's whole view unchanged"
                 (G.membershipOf susp 0, G.membershipOf frozen 0)
      val lone = G.step (G.kill (G.inject susp 2 1 0) 1) 5
      val () = checkStatus "live node 0 ages its suspicion of node 1 to Dead"
                 (G.Dead, G.statusInView lone 0 1)
    in
      ()
    end
end
