with Prolog.Known;
with Prolog.Writer;

package body Prolog.Errors is

   Pending : Stored;

   procedure Throw (Ball : Cell) is
   begin
      Free (Pending);
      Pending := Store (Ball);
      raise Thrown;
   end Throw;

   function Take_Ball return Cell is
      Result : constant Cell := Load (Pending);
   begin
      Free (Pending);
      return Result;
   end Take_Ball;

   function Ball_Image return String is
      T : constant Cell := Load (Pending);
   begin
      return Prolog.Writer.Image (T, (Quoted => True, others => <>));
   end Ball_Image;

   procedure Raise_Formal (Formal : Cell) with No_Return;
   Ctx_Name  : Atom_Id := Known.Nil;
   Ctx_Arity : Natural := 0;
   Ctx_Set   : Boolean := False;

   procedure Set_Context (Name : Atom_Id; Arity : Natural) is
   begin
      Ctx_Name := Name;
      Ctx_Arity := Arity;
      Ctx_Set := True;
   end Set_Context;

   procedure Clear_Context is
   begin
      Ctx_Set := False;
   end Clear_Context;

   procedure Raise_Formal (Formal : Cell) is
      Context : constant Cell :=
        (if Ctx_Set
         then Mk_Pair (Known.Slash, Mk_Atom (Ctx_Name),
                       Mk_Int (Long_Long_Integer (Ctx_Arity)))
         else New_Var);
   begin
      Throw (Mk_Pair (Known.Error, Formal, Context));
   end Raise_Formal;

   function A (S : String) return Cell is (Mk_Atom (Intern (S)));

   procedure Instantiation is
   begin
      Raise_Formal (A ("instantiation_error"));
   end Instantiation;

   procedure Type_Error (Kind : String; Culprit : Cell) is
   begin
      Raise_Formal (Mk_Pair (Intern ("type_error"), A (Kind), Culprit));
   end Type_Error;

   procedure Domain_Error (Kind : String; Culprit : Cell) is
   begin
      Raise_Formal (Mk_Pair (Intern ("domain_error"), A (Kind), Culprit));
   end Domain_Error;

   procedure Existence_Error (Kind : String; Culprit : Cell) is
   begin
      Raise_Formal (Mk_Pair (Intern ("existence_error"), A (Kind), Culprit));
   end Existence_Error;

   procedure Permission_Error (Action, Kind : String; Culprit : Cell) is
   begin
      Raise_Formal
        (Mk_Struct (Intern ("permission_error"),
                    (A (Action), A (Kind), Culprit)));
   end Permission_Error;

   procedure Representation_Error (What : String) is
   begin
      Raise_Formal (Mk_Struct (Intern ("representation_error"), (1 => A (What))));
   end Representation_Error;

   procedure Evaluation_Error (What : String) is
   begin
      Raise_Formal (Mk_Struct (Intern ("evaluation_error"), (1 => A (What))));
   end Evaluation_Error;

   procedure Resource_Error (What : String) is
   begin
      Raise_Formal (Mk_Struct (Intern ("resource_error"), (1 => A (What))));
   end Resource_Error;

end Prolog.Errors;
