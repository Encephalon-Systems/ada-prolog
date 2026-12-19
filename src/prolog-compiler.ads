--  The compiler: turns the program loaded in the interpreter into Ada.
--
--  Loading runs as usual (directives execute, op/3 and flags take effect);
--  Finish then walks the database and writes a package Compiled_Program
--  whose Register procedure recreates it. Clause heads become native
--  matching code (WAM-style get instructions with read and write modes),
--  facts with atomic arguments become constant tables, and bodies are
--  built as terms for the engine. The package links against the ada-prolog
--  runtime and Prolog.Main, so the result is a standalone executable with
--  the same command line as adaprolog.
package Prolog.Compiler is

   procedure Start;
   --  Call before loading: snapshots the operator table and records
   --  initialization/1 goals instead of running them.

   function Finish
     (Out_Dir     : String;
      Exe_Name    : String;
      Runtime_Dir : String;
      Build       : Boolean) return Boolean;
   --  Write Out_Dir/compiled_program.ads/.adb, main.adb and program.gpr;
   --  with Build, run gprbuild to make Out_Dir/Exe_Name. False on error
   --  (reported on standard error).

end Prolog.Compiler;
