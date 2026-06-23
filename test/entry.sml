(* entry.sml -- runs every suite and exits with a status code. *)

fun runAllSuites () =
  ( Harness.reset ()
  ; MakeTests.run ()
  ; HealthyTests.run ()
  ; FailureTests.run ()
  ; IncarnationTests.run ()
  ; DeterminismTests.run ()
  ; TraceTests.run ()
  ; Harness.run () )

fun main () =
  OS.Process.exit
    (if runAllSuites () then OS.Process.success else OS.Process.failure)
