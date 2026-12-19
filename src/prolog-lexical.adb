package body Prolog.Lexical with SPARK_Mode is

   function Needs_Quotes (S : String) return Boolean is
   begin
      if Is_Solo_Atom (S) then
         return False;
      elsif S'Length = 0 then
         return True;
      elsif Starts_Letter_Atom (S (S'First)) then
         for I in S'Range loop
            pragma Loop_Invariant
              (for all J in S'First .. I - 1 => Is_Alnum (S (J)));
            if not Is_Alnum (S (I)) then
               return True;
            end if;
         end loop;
         return False;
      elsif Is_Symbol (S (S'First)) then
         if S = "." then
            return True;
         end if;
         for I in S'Range loop
            pragma Loop_Invariant
              (for all J in S'First .. I - 1 => Is_Symbol (S (J)));
            if not Is_Symbol (S (I)) then
               return True;
            end if;
         end loop;
         return False;
      else
         return True;
      end if;
   end Needs_Quotes;

   Hex : constant String (1 .. 16) := "0123456789abcdef";

   function Quote (S : String) return String is
      R : String (1 .. 5 * S'Length + 2) := [others => ' '];
      J : Positive := 2;   --  next free position in R
   begin
      R (1) := ''';
      for I in S'Range loop
         pragma Loop_Invariant (J - 2 <= 5 * (I - S'First));
         pragma Loop_Invariant (J >= 2 + (I - S'First));
         pragma Loop_Invariant (R (1) = ''');
         pragma Loop_Invariant
           (for all K in 1 .. R'Last => not Is_Control (R (K)));
         declare
            C : constant Character := S (I);
            V : constant Natural := Character'Pos (C);
         begin
            case C is
               when ''' =>
                  R (J .. J + 1) := "\'";
                  J := J + 2;
               when '\' =>
                  R (J .. J + 1) := "\\";
                  J := J + 2;
               when ASCII.LF =>
                  R (J .. J + 1) := "\n";
                  J := J + 2;
               when ASCII.HT =>
                  R (J .. J + 1) := "\t";
                  J := J + 2;
               when ASCII.CR =>
                  R (J .. J + 1) := "\r";
                  J := J + 2;
               when ASCII.NUL .. ASCII.BS | ASCII.VT | ASCII.FF
                  | ASCII.SO .. ASCII.US | ASCII.DEL =>
                  R (J .. J + 1) := "\x";
                  J := J + 2;
                  if V >= 16 then
                     R (J) := Hex (V / 16 + 1);
                     J := J + 1;
                  end if;
                  R (J) := Hex (V mod 16 + 1);
                  R (J + 1) := '\';
                  J := J + 2;
               when others =>
                  R (J) := C;
                  J := J + 1;
            end case;
         end;
      end loop;
      R (J) := ''';
      return R (1 .. J);
   end Quote;

   function Var_Name (N : Long_Long_Integer) return String is
      Letter : constant Character :=
        Character'Val (Character'Pos ('A') + Integer (N mod 26));
   begin
      if N < 26 then
         return (1 => Letter);
      end if;
      declare
         Image : constant String := Long_Long_Integer'Image (N / 26);
      begin
         --  'Image of a non-negative number starts with a space.
         return Letter & Image (Image'First + 1 .. Image'Last);
      end;
   end Var_Name;

end Prolog.Lexical;
