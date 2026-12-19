with Ada.Containers.Hashed_Maps;
with Prolog.Known;

package body Prolog.Database is

   type Key_Type is record
      Name  : Atom_Id;
      Arity : Natural;
   end record;

   function Hash (K : Key_Type) return Ada.Containers.Hash_Type is
     (Ada.Containers.Hash_Type'Mod (Natural (K.Name) * 31 + K.Arity));

   package Pred_Maps is new Ada.Containers.Hashed_Maps
     (Key_Type, Pred_Access, Hash, "=");

   Table : Pred_Maps.Map;
   Gen   : Natural := 1;

   function Find (Name : Atom_Id; Arity : Natural) return Pred_Access is
      Pos : constant Pred_Maps.Cursor := Table.Find ((Name, Arity));
   begin
      return (if Pred_Maps.Has_Element (Pos) then Pred_Maps.Element (Pos)
              else null);
   end Find;

   function Get (Name : Atom_Id; Arity : Natural) return Pred_Access is
      P : Pred_Access := Find (Name, Arity);
   begin
      if P = null then
         P := new Pred_Rec'(Name => Name, Arity => Arity, others => <>);
         Table.Insert ((Name, Arity), P);
      end if;
      return P;
   end Get;

   function Generation return Natural is (Gen);

   function Key_Of (First_Arg : Cell) return Cell is
   begin
      case First_Arg.T is
         when Atm | Int | Flt =>
            return First_Arg;
         when Str =>
            return (T => Fun, Name => Functor (First_Arg),
                    Arity => Prolog.Terms.Arity (First_Arg));
         when others =>
            return (T => Ref, Addr => 0);
      end case;
   end Key_Of;

   function Same_Key (A, B : Cell) return Boolean is
   begin
      if A.T = Ref or else B.T = Ref then
         return True;
      elsif A.T /= B.T then
         return False;
      end if;
      case A.T is
         when Atm => return A.Atom = B.Atom;
         when Int => return A.Ival = B.Ival;
         when Flt => return A.Fval = B.Fval;
         when Fun => return A.Name = B.Name and then A.Arity = B.Arity;
         when others => return True;
      end case;
   end Same_Key;

   function Matches (C : Clause_Access; Key : Cell; Gen : Natural)
     return Boolean is
     (C.Born <= Gen and then Gen < C.Died and then Same_Key (C.Key, Key));

   function Next_Match (P : Pred_Access; From : Positive; Key : Cell;
                        Gen : Natural) return Natural is
   begin
      for I in From .. Natural (P.Clauses.Length) loop
         if Matches (P.Clauses (I), Key, Gen) then
            return I;
         end if;
      end loop;
      return 0;
   end Next_Match;

   procedure Add_Clause (P : Pred_Access; Head, Body_T : Cell;
                         At_End : Boolean := True;
                         Code : Clause_Code := null;
                         Code_Index : Natural := 0) is
      H   : constant Cell := Deref (Head);
      Key : constant Cell :=
        (if H.T = Str then Key_Of (Deref (Arg (H, 1)))
         else (T => Ref, Addr => 0));
      C   : constant Clause_Access := new Clause_Rec'
        (Term => Store (Mk_Pair (Known.Neck, H, Body_T)),
         Key  => Key,
         Born => Gen + 1,
         Died => Natural'Last,
         Code => Code,
         Code_Index => Code_Index);
   begin
      Gen := Gen + 1;
      if At_End then
         P.Clauses.Append (C);
      else
         P.Clauses.Prepend (C);
      end if;
   end Add_Clause;

   procedure Erase (C : Clause_Access) is
   begin
      if C.Died = Natural'Last then
         Gen := Gen + 1;
         C.Died := Gen;
      end if;
   end Erase;

   procedure Clear (P : Pred_Access) is
   begin
      for C of P.Clauses loop
         Erase (C);
      end loop;
   end Clear;

   function Has_Clauses (P : Pred_Access) return Boolean is
   begin
      for C of P.Clauses loop
         if C.Died = Natural'Last then
            return True;
         end if;
      end loop;
      return False;
   end Has_Clauses;

   function All_Preds return Pred_Array is
      Result : Pred_Array (1 .. Natural (Table.Length));
      I      : Natural := 0;
   begin
      for P of Table loop
         I := I + 1;
         Result (I) := P;
      end loop;
      return Result;
   end All_Preds;

end Prolog.Database;
