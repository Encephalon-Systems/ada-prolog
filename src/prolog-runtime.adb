with Ada.Containers.Vectors;
with Prolog.Engine;
with Prolog.Known;

package body Prolog.Runtime is

   use Prolog.Database;

   procedure Set_Atom_Count (N : Natural) is
   begin
      Atoms := new Atom_Map'(1 .. N => 0);
   end Set_Atom_Count;

   procedure Set_Atom (K : Positive; Name : String) is
   begin
      Atoms (K) := Intern (Name);
   end Set_Atom;

   function Get_Atom (X : Cell; Atom : Atom_Id) return Boolean is
      D : constant Cell := Deref (X);
   begin
      case D.T is
         when Ref =>
            Bind (D, Mk_Atom (Atom));
            return True;
         when Atm =>
            return D.Atom = Atom;
         when others =>
            return False;
      end case;
   end Get_Atom;

   function Get_Int (X : Cell; I : LLI) return Boolean is
      D : constant Cell := Deref (X);
   begin
      case D.T is
         when Ref =>
            Bind (D, Mk_Int (I));
            return True;
         when Int =>
            return D.Ival = I;
         when others =>
            return False;
      end case;
   end Get_Int;

   function Get_Float (X : Cell; F : Long_Float) return Boolean is
      D : constant Cell := Deref (X);
   begin
      case D.T is
         when Ref =>
            Bind (D, Mk_Float (F));
            return True;
         when Flt =>
            return D.Fval = F;
         when others =>
            return False;
      end case;
   end Get_Float;

   procedure Get_Struct
     (X : Cell; Name : Atom_Id; N : Positive; S : out Cell;
      Mode : out Match_Mode)
   is
      D : constant Cell := Deref (X);
   begin
      case D.T is
         when Ref =>
            S := New_Struct (Name, N);
            Bind (D, S);
            Mode := Write;
         when Str =>
            if Functor (D) = Name and then Arity (D) = N then
               S := D;
               Mode := Read;
            else
               S := D;
               Mode := No_Match;
            end if;
         when others =>
            S := D;
            Mode := No_Match;
      end case;
   end Get_Struct;

   function Match_Fact
     (Goal : Cell; Table : Fact_Table; Row : Positive; Body_T : out Cell)
     return Boolean is
   begin
      Body_T := Mk_Atom (Known.True_A);
      for J in Table'Range (2) loop
         declare
            V  : Value renames Table (Row, J);
            X  : constant Cell := Arg (Goal, J);
            OK : constant Boolean :=
              (case V.Kind is
                  when V_Atom  => Get_Atom (X, Atoms (V.Atom)),
                  when V_Int   => Get_Int (X, V.Int),
                  when V_Float => Get_Float (X, V.Flt));
         begin
            if not OK then
               return False;
            end if;
         end;
      end loop;
      return True;
   end Match_Fact;

   procedure Define
     (Name          : Atom_Id;
      Arity         : Natural;
      Count         : Natural;
      Code          : Prolog.Database.Clause_Code;
      Dynamic       : Boolean := False;
      Multifile     : Boolean := False;
      Discontiguous : Boolean := False;
      File          : String := "")
   is
      P : constant Pred_Access := Get (Name, Arity);
   begin
      Clear (P);
      P.Library := False;
      P.Dynamic := Dynamic;
      P.Multifile := Multifile;
      P.Discontiguous := Discontiguous;
      P.File := Intern (File);
      for I in 1 .. Count loop
         declare
            Mark  : constant Index := Heap_Top;
            Trail : constant Natural := Trail_Top;
            Goal  : constant Cell :=
              (if Arity = 0 then Mk_Atom (Name) else New_Struct (Name, Arity));
            Body_T : Cell;
         begin
            if not Code (Goal, I, Body_T) then
               raise Program_Error with "compiled clause does not match";
            end if;
            Add_Clause (P, Goal, Deref (Body_T),
                        Code       => (if Dynamic then null else Code),
                        Code_Index => I);
            Undo_To (Trail);
            Reset_Heap (Mark);
         end;
      end loop;
   end Define;

   package Stored_Vectors is new Ada.Containers.Vectors (Positive, Stored);
   Inits : Stored_Vectors.Vector;

   procedure Add_Initialization (Goal : Cell) is
   begin
      Inits.Append (Store (Goal));
   end Add_Initialization;

   function Run_Initialization return Boolean is
      OK : Boolean := True;
   begin
      for G of Inits loop
         if not Prolog.Engine.Solve_Once_Reset (Load (G), "initialization")
         then
            OK := False;
         end if;
      end loop;
      return OK;
   end Run_Initialization;

end Prolog.Runtime;
