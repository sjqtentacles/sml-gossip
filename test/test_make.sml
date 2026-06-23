(* test_make.sml -- the initial cluster state and the `converged` predicate.

   A freshly `make`d cluster has every node actually alive and every node's view
   listing all peers as `Alive` at incarnation 0. Because all views agree, the
   cluster is trivially converged before any round runs. We also pin the exact
   membership list so any accidental change to the initial state is caught. *)

structure MakeTests =
struct
  open Support
  structure G = Gossip

  fun mk n = G.make { nodes = n, seed = 0w1, suspectTimeout = 3 }

  fun run () =
    let
      val () = Harness.section "make: initial state is all-alive and converged"
      val c = mk 4
      val () = Harness.checkInt "size = 4" (4, G.size c)
      val () = Harness.checkBool "node 0 actually alive" (true, G.isAlive c 0)
      val () = Harness.checkBool "node 3 actually alive" (true, G.isAlive c 3)
      val () = Harness.checkBool "node 4 out of range -> not alive"
                 (false, G.isAlive c 4)

      val allAlive =
        [(0, G.Alive), (1, G.Alive), (2, G.Alive), (3, G.Alive)]
      val () = checkMembership "node 0 view = all alive"
                 (allAlive, G.membershipOf c 0)
      val () = checkMembership "node 2 view = all alive"
                 (allAlive, G.membershipOf c 2)
      val () = Harness.checkInt "incarnation of 1 in 0's view = 0"
                 (0, G.incarnationInView c 0 1)
      val () = Harness.checkBool "fresh cluster converged" (true, G.converged c)
      val () = checkStatus "agreedStatus 1 = Alive (SOME)"
                 (G.Alive,
                  case G.agreedStatus c 1 of SOME s => s | NONE => G.Dead)

      val () = Harness.section "make: degenerate clusters"
      val c0 = mk 0
      val () = Harness.checkBool "empty cluster converged" (true, G.converged c0)
      val () = Harness.checkInt "empty cluster size 0" (0, G.size c0)
      val c1 = mk 1
      val () = Harness.checkBool "single-node cluster converged"
                 (true, G.converged c1)
      val () = Harness.checkBool "make rejects negative nodes"
                 (true,
                  (ignore (G.make { nodes = ~1, seed = 0w1, suspectTimeout = 1 });
                   false) handle Domain => true | _ => false)
    in
      ()
    end
end
