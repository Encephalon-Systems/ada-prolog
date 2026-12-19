with Prolog.Atoms; use Prolog.Atoms;
with Prolog.Terms; use Prolog.Terms;

--  The solver: an iterative machine with a continuation (frame) stack and
--  a choicepoint stack, plus consult and the registration of built-ins.
package Prolog.Engine is

   procedure Initialize;
   --  Install the built-ins and load the prelude. Call once.

   --  Running goals ----------------------------------------------------

   type Query_Callback is access procedure (Solution_Number : Positive;
                                            More : out Boolean);
   --  Called with each solution in turn while its bindings are in place.
   --  Set More to False to stop.

   function Solve (Goal : Cell; On_Solution : Query_Callback) return Natural;
   --  Run Goal, calling On_Solution for each answer; returns the number
   --  of answers. Exceptions are reported as Prolog.Errors.Thrown, with
   --  the machine reset to the state before the call.

   function Solve_Once (Goal : Cell) return Boolean;
   --  First solution only; bindings stay in place on success.

   --  Loading ----------------------------------------------------------

   procedure Consult (File : String);
   --  Load a file. Directives run as they are read; errors are reported
   --  on standard error and loading continues.

   procedure Consult_Text (Text : String; Name : String; Library : Boolean);

   Run_Initialization : Boolean := True;
   --  Whether initialization/1 directives run after loading their file.

   type Goal_Hook is access procedure (Goal : Cell);
   Initialization_Hook : Goal_Hook := null;
   --  When set, each initialization/1 goal is passed here as it is read
   --  instead of being run (the compiler records them).

   function Solve_Once_Reset (Goal : Cell; Where : String) return Boolean;
   --  Run Goal once, report a failure or an uncaught exception as a
   --  warning naming Where, and undo its bindings.

   Halt_Requested : exception;
   Exit_Code : Integer := 0;

   --  Built-ins --------------------------------------------------------

   type Det_Builtin is access function (Args : Cell_Array) return Boolean;
   --  Deterministic: succeed (True) or fail.

   type Nondet_Builtin is access function
     (Args : Cell_Array; State : in out Long_Long_Integer; Gen : Natural;
      More : out Boolean) return Boolean;
   --  Called with State = 0 first. To offer another solution, update State
   --  and set More; the engine retries with that State on backtracking.

   procedure Register (Name : String; Arity : Natural; F : Det_Builtin);
   procedure Register (Name : String; Arity : Natural; F : Nondet_Builtin);

   function Is_Builtin (Name : Atom_Id; Arity : Natural) return Boolean;
   function Is_Control (Name : Atom_Id; Arity : Natural) return Boolean;

   Unknown_Error : Boolean := True;   --  the "unknown" flag: error or fail

   function Inference_Count return Long_Long_Integer;

   procedure Warn (Message : String);
   --  A warning on standard error.

   function Current_File return Atom_Id;
   --  The file being consulted, or the empty atom.

end Prolog.Engine;
