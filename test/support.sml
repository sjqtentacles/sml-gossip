(* support.sml -- shared helpers for the sml-gossip tests.

   The simulator is integer/enum valued: every assertion compares exact node
   ids, exact statuses, exact incarnation numbers, or exact booleans. There are
   no reals anywhere in the protocol, so (unlike a numeric library) we never
   need an epsilon -- structural equality is the right tool, and it is exactly
   what the determinism test relies on to assert two runs are identical. *)

structure Support =
struct
  structure G = Gossip

  fun statusEq (a : G.status, b : G.status) = (a = b)

  fun statusListToString xs =
    "[" ^ String.concatWith ","
      (List.map (fn (i, s) => Int.toString i ^ ":" ^ G.statusToString s) xs)
    ^ "]"

  fun checkStatus name (expected, actual) =
    Harness.check name (statusEq (expected, actual))

  (* Compare two full membership lists [(id,status)] structurally and report a
     readable diff on failure. *)
  fun checkMembership name (expected, actual) =
    if expected = actual then Harness.check name true
    else
      ( Harness.check name false
      ; print ("       expected " ^ statusListToString expected ^ "\n")
      ; print ("       actual   " ^ statusListToString actual ^ "\n") )

  (* Run `step` for `k` rounds starting at logical tick `t0`, one tick per
     round, returning the resulting cluster. *)
  fun steps c t0 k =
    let
      fun go (c, _, 0) = c
        | go (c, t, n) = go (G.step c t, t + 1, n - 1)
    in
      go (c, t0, k)
    end
end
