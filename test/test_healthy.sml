(* test_healthy.sml -- a healthy cluster stays converged on all-alive.

   With no failures, every probe succeeds, no node is ever suspected, and the
   views never diverge from "everyone Alive". After an arbitrary number of
   rounds the cluster is still converged and every node's view is all-alive, and
   no incarnation has been bumped (nobody had to refute anything). *)

structure HealthyTests =
struct
  open Support
  structure G = Gossip

  val nodes = 6
  fun mk () = G.make { nodes = nodes, seed = 0w12345, suspectTimeout = 3 }

  val allAlive =
    List.tabulate (nodes, fn i => (i, G.Alive))

  fun run () =
    let
      val () = Harness.section "healthy: no failures -> stays all-alive"
      val c = steps (mk ()) 0 40

      val () = Harness.checkBool "healthy cluster converged after 40 rounds"
                 (true, G.converged c)

      (* every node's view is all-alive *)
      val viewsOk =
        List.all (fn i => G.membershipOf c i = allAlive)
          (List.tabulate (nodes, fn i => i))
      val () = Harness.checkBool "every view is all-alive" (true, viewsOk)

      (* no refutation happened: all incarnations still 0 *)
      val incsZero =
        List.all
          (fn i => List.all (fn j => G.incarnationInView c i j = 0)
                     (List.tabulate (nodes, fn j => j)))
          (List.tabulate (nodes, fn i => i))
      val () = Harness.checkBool "no incarnation bumped in a healthy cluster"
                 (true, incsZero)

      val () = checkStatus "everyone agrees node 4 is Alive"
                 (G.Alive,
                  case G.agreedStatus c 4 of SOME s => s | NONE => G.Dead)
    in
      ()
    end
end
