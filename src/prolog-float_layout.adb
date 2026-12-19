package body Prolog.Float_Layout with SPARK_Mode is

   function Strip_Zeros (D : String) return String is
      Last : Natural := D'Last;
   begin
      while Last > D'First and then D (Last) = '0' loop
         pragma Loop_Invariant (Last in D'Range);
         pragma Loop_Variant (Decreases => Last);
         Last := Last - 1;
      end loop;
      declare
         L : constant Positive := Last;
         R : constant String (1 .. L - D'First + 1) := D (D'First .. L);
      begin
         return R;
      end;
   end Strip_Zeros;

   function Image (N : Natural) return String
     with Post => Image'Result'First = 1
                  and then Image'Result'Length in 1 .. 10
                  and then (for all C of Image'Result => C in Digit);
   --  N in decimal, without the leading space of 'Image.

   function Image (N : Natural) return String is
      Buf : String (1 .. 10) := [others => '0'];
      V   : Natural := N;
      I   : Natural := 10;
   begin
      loop
         pragma Loop_Invariant (I in 1 .. 10);
         pragma Loop_Invariant (for all C of Buf => C in Digit);
         pragma Loop_Variant (Decreases => I);
         Buf (I) := Character'Val (Character'Pos ('0') + V mod 10);
         V := V / 10;
         exit when V = 0 or else I = 1;
         I := I - 1;
      end loop;
      declare
         First : constant Positive := I;
         R : constant String (1 .. 11 - First) := Buf (First .. 10);
      begin
         return R;
      end;
   end Image;

   function Dot_At (S : String; K : Positive) return Boolean is
     (K > S'First and then K < S'Last
      and then S (K) = '.' and then S (K - 1) in Digit
      and then S (K + 1) in Digit);
   --  S has the float dot at K.

   Cap : constant := 2 * Max_Digits + 20;

   function Dot (Left, Right : String) return String
     with Pre  => Left'Length in 1 .. 2 * Max_Digits
                  and then Right'Length in 1 .. 2 * Max_Digits
                  and then Left (Left'Last) in Digit
                  and then Right (Right'First) in Digit,
          Post => Dot'Result'First = 1
                  and then Dot'Result'Length = Left'Length + Right'Length + 1
                  and then Dot_At (Dot'Result, Left'Length + 1);
   --  Left & "." & Right.

   function Dot (Left, Right : String) return String is
      R : String (1 .. Left'Length + Right'Length + 1) := [others => '0'];
   begin
      R (1 .. Left'Length) := Left;
      R (Left'Length + 1) := '.';
      R (Left'Length + 2 .. R'Last) := Right;
      pragma Assert (R (Left'Length) = Left (Left'Last));
      pragma Assert (R (Left'Length + 2) = Right (Right'First));
      return R;
   end Dot;

   function Around (Prefix, S, Suffix : String; K : Positive) return String
     with Pre  => S'First = 1 and then Dot_At (S, K)
                  and then Prefix'Length <= 1
                  and then S'Length + Suffix'Length <= Cap - 1,
          Post => Around'Result'First = 1
                  and then Around'Result'Length
                           = Prefix'Length + S'Length + Suffix'Length
                  and then Dot_At (Around'Result, K + Prefix'Length);
   --  Prefix & S & Suffix, which moves the dot by the prefix length.

   function Around (Prefix, S, Suffix : String; K : Positive) return String
   is
      P : constant Natural := Prefix'Length;
      R : String (1 .. P + S'Length + Suffix'Length) := [others => '0'];
   begin
      R (1 .. P) := Prefix;
      R (P + 1 .. P + S'Length) := S;
      R (P + S'Length + 1 .. R'Last) := Suffix;
      pragma Assert (R (K + P) = S (K));
      pragma Assert (R (K + P - 1) = S (K - 1));
      pragma Assert (R (K + P + 1) = S (K + 1));
      return R;
   end Around;

   function Layout (Negative : Boolean; D : String; Exp : Exponent)
     return String
   is
      S    : constant String := Strip_Zeros (D);
      Sign : constant String := (if Negative then "-" else "");
   begin
      if Exp in 0 .. 15 then
         --  The first Exp + 1 digits go before the point, padded with
         --  zeros; the rest (or "0") after it.
         declare
            Int_Len  : constant Positive := Exp + 1;
            Int_Part : constant String (1 .. Int_Len) :=
              [for I in 1 .. Int_Len =>
                 (if I <= S'Length then S (I) else '0')];
            Frac : constant String :=
              (if S'Length > Int_Len then S (Int_Len + 1 .. S'Last) else "0");
            M    : constant String := Dot (Int_Part, Frac);
            R    : constant String := Around (Sign, M, "", Int_Len + 1);
         begin
            pragma Assert (Dot_At (R, Int_Len + 1 + Sign'Length));
            return R;
         end;
      elsif Exp in -5 .. -1 then
         declare
            Zeros : constant String (1 .. -Exp - 1) := [others => '0'];
            M     : constant String := Dot ("0", Zeros & S);
            R     : constant String := Around (Sign, M, "", 2);
         begin
            pragma Assert (Dot_At (R, 2 + Sign'Length));
            return R;
         end;
      else
         declare
            M : constant String :=
              Dot (S (1 .. 1), (if S'Length > 1 then S (2 .. S'Last) else "0"));
            E : constant String :=
              "e" & (if Exp < 0 then "-" & Image (-Exp) else Image (Exp));
            R : constant String := Around (Sign, M, E, 2);
         begin
            pragma Assert (Dot_At (R, 2 + Sign'Length));
            return R;
         end;
      end if;
   end Layout;

end Prolog.Float_Layout;
