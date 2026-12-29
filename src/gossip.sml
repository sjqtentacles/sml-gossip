(* gossip.sml

   A pure, deterministic SWIM-style epidemic membership and failure-detection
   simulator. See gossip.sig for the contract and the protocol overview.

   Representation. The cluster is an immutable record:

     nodes          : int                 (* node ids are 0 .. nodes-1        *)
     suspectTimeout : int                 (* ticks a Suspect may live         *)
     rng            : Prng.SplitMix64.state  (* threaded seeded generator     *)
     alive          : bool list           (* actual liveness, index = id      *)
     views          : entry list list     (* views[i][j] = i's opinion of j   *)

   Each `entry` is { status, incarnation, suspectSince }. `suspectSince` is the
   logical tick at which the entry first became `Suspect` (only meaningful while
   status = Suspect), used to age suspects out to Dead after `suspectTimeout`
   ticks.

   All randomness comes from the threaded SplitMix64 generator; nothing reads a
   clock or ambient randomness, so the whole trace is reproducible. *)

structure Gossip :> GOSSIP =
struct
  structure R = Prng.SplitMix64

  datatype status = Alive | Suspect | Dead

  type entry = { status : status, incarnation : int, suspectSince : int }

  type cluster =
    { nodes : int
    , suspectTimeout : int
    , rng : R.state
    , alive : bool list
    , views : entry list list }

  fun statusToString Alive = "Alive"
    | statusToString Suspect = "Suspect"
    | statusToString Dead = "Dead"

  (* Severity rank for ordering at equal incarnation. *)
  fun rank Alive = 0
    | rank Suspect = 1
    | rank Dead = 2

  (* ---- small pure list helpers (avoid ListMergeSort; lists are tiny) ---- *)

  fun nth (xs, i) = List.nth (xs, i)

  (* functional update of a list at index i *)
  fun setNth (xs, i, v) =
    let
      fun go (_, []) = []
        | go (k, y :: ys) = (if k = i then v else y) :: go (k + 1, ys)
    in
      go (0, xs)
    end

  (* map with the element index (List.mapi is not Basis-standard). *)
  fun mapiL f xs =
    let
      fun go (_, []) = []
        | go (k, y :: ys) = f (k, y) :: go (k + 1, ys)
    in
      go (0, xs)
    end

  fun tabulate (n, f) = List.tabulate (n, f)

  val initEntry : entry = { status = Alive, incarnation = 0, suspectSince = 0 }

  (* ---------------------------------------------------------------- make --- *)

  fun make { nodes, seed, suspectTimeout } =
    if nodes < 0 orelse suspectTimeout < 0 then raise Domain
    else
      { nodes = nodes
      , suspectTimeout = suspectTimeout
      , rng = R.seed seed
      , alive = tabulate (nodes, fn _ => true)
      , views = tabulate (nodes, fn _ => tabulate (nodes, fn _ => initEntry)) }

  fun size (c : cluster) = #nodes c

  fun inRange (c : cluster) i = i >= 0 andalso i < #nodes c

  fun isAlive (c : cluster) i =
    inRange c i andalso nth (#alive c, i)

  (* ---------------------------------------------------------- merge logic --- *)

  (* Order two opinions of the SAME node: higher incarnation wins; at equal
     incarnation, the more severe status wins; otherwise keep the existing one.
     Returns the entry that should be retained. *)
  fun mergeEntry (cur : entry, inc : entry) : entry =
    if #incarnation inc > #incarnation cur then inc
    else if #incarnation inc < #incarnation cur then cur
    else (* equal incarnation: prefer more severe status *)
      if rank (#status inc) > rank (#status cur) then inc
      else cur

  (* Merge view `src` (a node's table) into `dst`, entry by entry. *)
  fun mergeViews (dst : entry list, src : entry list) : entry list =
    ListPair.mapEq mergeEntry (dst, src)

  (* ----------------------------------------------------------------- kill --- *)

  fun kill (c : cluster) i =
    if not (inRange c i) orelse not (nth (#alive c, i)) then c
    else
      { nodes = #nodes c
      , suspectTimeout = #suspectTimeout c
      , rng = #rng c
      , alive = setNth (#alive c, i, false)
      , views = #views c }

  (* forward declaration of `suspect` is below; inject reuses its logic. *)
  fun suspectEntry (cur : entry, t : int) : entry =
    case #status cur of
      Alive => { status = Suspect, incarnation = #incarnation cur, suspectSince = t }
    | _ => cur

  fun inject (c : cluster) i j t =
    if not (inRange c i) orelse not (inRange c j) then c
    else
      let
        val iRow = nth (#views c, i)
        val cur = nth (iRow, j)
        val iRow' = setNth (iRow, j, suspectEntry (cur, t))
      in
        { nodes = #nodes c
        , suspectTimeout = #suspectTimeout c
        , rng = #rng c
        , alive = #alive c
        , views = setNth (#views c, i, iRow') }
      end

  (* ----------------------------------------------------------- accessors --- *)

  fun viewEntry (c : cluster) i j : entry =
    if inRange c i andalso inRange c j then nth (nth (#views c, i), j)
    else { status = Dead, incarnation = 0, suspectSince = 0 }

  fun statusInView c i j = #status (viewEntry c i j)
  fun incarnationInView c i j = #incarnation (viewEntry c i j)

  fun membershipOf (c : cluster) i =
    if not (inRange c i) then []
    else
      let val v = nth (#views c, i)
      in mapiL (fn (j, e) => (j, #status e)) v end

  (* --------------------------------------------------------- convergence --- *)

  fun liveNodes (c : cluster) =
    List.filter (fn i => nth (#alive c, i)) (tabulate (#nodes c, fn i => i))

  (* All live nodes agree on every node's status. *)
  fun converged (c : cluster) =
    let
      val live = liveNodes c
    in
      case live of
        [] => true
      | (i0 :: rest) =>
          List.all
            (fn j =>
               let val s0 = statusInView c i0 j
               in List.all (fn i => statusInView c i j = s0) rest end)
            (tabulate (#nodes c, fn j => j))
    end

  fun agreedStatus (c : cluster) j =
    case liveNodes c of
      [] => NONE
    | (i0 :: rest) =>
        let val s0 = statusInView c i0 j
        in if List.all (fn i => statusInView c i j = s0) rest
           then SOME s0 else NONE
        end

  (* --------------------------------------------------------------- step --- *)

  (* Refutation: if node i's own view of itself is not Alive but i is actually
     alive, i bumps its incarnation and re-announces itself Alive. Applied to
     i's own row. *)
  fun refute (selfRow : entry list, i : int) : entry list =
    let val self = nth (selfRow, i)
    in
      case #status self of
        Alive => selfRow
      | _ =>
          setNth (selfRow, i,
            { status = Alive
            , incarnation = #incarnation self + 1
            , suspectSince = 0 })
    end

  (* Age out: any Suspect entry older than suspectTimeout becomes Dead. *)
  fun ageRow (row : entry list, t : int, timeout : int) : entry list =
    List.map
      (fn e =>
         case #status e of
           Suspect =>
             if t - #suspectSince e > timeout
             then { status = Dead
                  , incarnation = #incarnation e
                  , suspectSince = #suspectSince e }
             else e
         | _ => e)
      row

  (* Record that prober `i` found peer `j` unresponsive: mark j Suspect in i's
     row, unless i already holds something at least as severe at this/greater
     incarnation. New suspicion stamps `suspectSince = t`. *)
  fun suspect (row : entry list, j : int, t : int) : entry list =
    setNth (row, j, suspectEntry (nth (row, j), t))

  fun step (c : cluster) t =
    let
      val n = #nodes c
      val timeout = #suspectTimeout c

      (* Process node i's round. Threads (views, rng) through. Only actually
         alive nodes act. *)
      fun doNode (i, (views, rng)) =
        if not (nth (#alive c, i)) then (views, rng)
        else if n <= 1 then (views, rng)
        else
          let
            (* pick a random peer j <> i in [0, n-1] *)
            val (r, rng') = R.intRange (0, n - 2) rng
            val j = if r >= i then r + 1 else r

            val iRow0 = nth (views, i)
          in
            if nth (#alive c, j) then
              (* successful probe: exchange and merge tables both ways *)
              let
                val jRow0 = nth (views, j)
                (* each node refutes stale suspicions about itself, and the
                   refutation is part of what it tells its partner *)
                val iRow1 = refute (mergeViews (iRow0, jRow0), i)
                val jRow1 = refute (mergeViews (jRow0, iRow0), j)
                val iRow2 = mergeViews (iRow1, jRow1)
                val jRow2 = mergeViews (jRow1, iRow1)
                val views1 = setNth (views, i, iRow2)
                val views2 = setNth (views1, j, jRow2)
              in
                (views2, rng')
              end
            else
              (* probe target is actually dead: suspect it in i's own view *)
              let
                val iRow1 = suspect (iRow0, j, t)
                val iRow2 = refute (iRow1, i)
                val views1 = setNth (views, i, iRow2)
              in
                (views1, rng')
              end
          end

      val ids = tabulate (n, fn i => i)
      val (viewsAfter, rngAfter) =
        List.foldl doNode (#views c, #rng c) ids

      (* age out suspects after the round's interactions, in live nodes' views
         only: a killed node no longer updates its view *)
      val viewsAged =
        mapiL (fn (i, row) =>
                 if nth (#alive c, i) then ageRow (row, t, timeout) else row)
              viewsAfter
    in
      { nodes = n
      , suspectTimeout = timeout
      , rng = rngAfter
      , alive = #alive c
      , views = viewsAged }
    end
end
