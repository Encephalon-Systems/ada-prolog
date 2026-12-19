with Prolog.Atoms; use Prolog.Atoms;
with Prolog.Terms; use Prolog.Terms;

--  Prolog exceptions. throw/1 stores the ball off the heap and raises the
--  Ada exception Thrown; the engine catches it and searches for catch/3.
package Prolog.Errors is

   Thrown : exception;

   procedure Throw (Ball : Cell) with No_Return;
   function Take_Ball return Cell;
   --  The pending ball, loaded onto the heap; clears it.
   function Ball_Image return String;
   --  The pending ball as text (for uncaught errors).

   procedure Set_Context (Name : Atom_Id; Arity : Natural);
   procedure Clear_Context;
   --  The predicate indicator the next formal error names as its context,
   --  as in error(type_error(integer, a), atom_length/2). With none set the
   --  context is a fresh variable.

   --  error(Formal, Context) helpers.
   procedure Instantiation with No_Return;
   procedure Type_Error (Kind : String; Culprit : Cell) with No_Return;
   procedure Domain_Error (Kind : String; Culprit : Cell) with No_Return;
   procedure Existence_Error (Kind : String; Culprit : Cell) with No_Return;
   procedure Permission_Error (Action, Kind : String; Culprit : Cell)
     with No_Return;
   procedure Representation_Error (What : String) with No_Return;
   procedure Evaluation_Error (What : String) with No_Return;
   procedure Resource_Error (What : String) with No_Return;

end Prolog.Errors;
