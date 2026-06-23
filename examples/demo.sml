(* demo.sml

   A tour of `sml-gossip`: stand up a small simulated cluster on top of the
   vendored seeded `sml-prng`, kill a node, and watch the SWIM-style failure
   detector + epidemic dissemination drive every survivor to agree the node is
   Dead -- all from one deterministic, logical-tick-driven state machine.

   The output is byte-identical across MLton and Poly/ML: the only randomness is
   the seeded PRNG threaded through the cluster, and "time" is the logical tick
   we pass to each `step`. Run with `make example`. *)

structure G = Gossip

fun line s = print (s ^ "\n")

val nodes = 6
val victim = 4
val seed = 0wxC0FFEE : Word64.word

fun statusChar G.Alive = "A"
  | statusChar G.Suspect = "S"
  | statusChar G.Dead = "D"

(* one row per node: its single-letter view of every node *)
fun showViews c =
  List.app
    (fn i =>
       let
         val cells =
           List.map (fn (_, s) => statusChar s) (G.membershipOf c i)
         val tag = if G.isAlive c i then " " else "x"  (* x = actually failed *)
       in
         line ("  node " ^ Int.toString i ^ tag ^ " |" ^ String.concatWith " " cells)
       end)
    (List.tabulate (nodes, fn i => i))

fun agreedLine c =
  case G.agreedStatus c victim of
    SOME s => "all live nodes agree node " ^ Int.toString victim
              ^ " is " ^ G.statusToString s
  | NONE => "live nodes still disagree about node " ^ Int.toString victim

fun roundLabel t = "--- after tick " ^ Int.toString t ^ " "
                   ^ "------------------------------------"

fun runTo (c, t, target) =
  if t >= target then c else runTo (G.step c t, t + 1, target)

val () = line "=== sml-gossip demo =========================================="
val () = line ""
val () = line ("Cluster of " ^ Int.toString nodes
               ^ " nodes, seeded PRNG (all peer choices deterministic),")
val () = line ("suspectTimeout = 2 logical ticks. Legend: A=Alive S=Suspect D=Dead,")
val () = line ("trailing 'x' marks a node that has actually failed.")
val () = line ""

val c0 = G.make { nodes = nodes, seed = seed, suspectTimeout = 2 }
val () = line "Initial views (everyone sees everyone Alive):"
val () = showViews c0
val () = line ""

(* run a few healthy rounds, then kill the victim at tick 3 *)
val c3 = runTo (c0, 0, 3)
val () = line ("Killing node " ^ Int.toString victim ^ " at tick 3.")
val cK = G.kill c3 victim
val () = line ""

val () = line (roundLabel 5)
val c6 = runTo (cK, 3, 6)
val () = showViews c6
val () = line ("  " ^ agreedLine c6)
val () = line ""

val () = line (roundLabel 12)
val c13 = runTo (c6, 6, 13)
val () = showViews c13
val () = line ("  " ^ agreedLine c13)
val () = line ""

val () = line (roundLabel 25)
val c26 = runTo (c13, 13, 26)
val () = showViews c26
val () = line ("  " ^ agreedLine c26)
val () = line ("  converged = " ^ Bool.toString (G.converged c26))
val () = line ""

val () = line "==============================================================="
