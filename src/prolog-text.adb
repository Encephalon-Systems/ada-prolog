package body Prolog.Text with SPARK_Mode is

   function Is_Cont (S : String; I : Positive) return Boolean is
     (I in S'Range and then Byte (S, I) / 64 = 2);
   --  A continuation byte, 10xxxxxx.

   procedure Decode (S : String; Pos : in out Positive; Code : out Code_Point)
   is
      P  : constant Positive := Pos;
      C0 : constant Natural := Byte (S, P);
      V  : Natural;
   begin
      --  The fallback: one byte, decoded as itself.
      Code := C0;
      Pos := P + 1;

      if C0 in 16#C2# .. 16#DF# and then Is_Cont (S, P + 1) then
         --  C0 >= C2 rules out the overlong forms C0 and C1.
         V := (C0 - 16#C0#) * 64 + Byte (S, P + 1) mod 64;
         pragma Assert (V / 64 = C0 - 16#C0#);
         pragma Assert (V mod 64 = Byte (S, P + 1) mod 64);
         pragma Assert (S (P) = Char (16#C0# + V / 64));
         pragma Assert (S (P + 1) = Char (16#80# + V mod 64));
         Code := V;
         Pos := P + 2;

      elsif C0 in 16#E0# .. 16#EF#
        and then Is_Cont (S, P + 1) and then Is_Cont (S, P + 2)
      then
         V := ((C0 - 16#E0#) * 64 + Byte (S, P + 1) mod 64) * 64
              + Byte (S, P + 2) mod 64;
         if V >= 16#800# then
            pragma Assert (V / 4096 = C0 - 16#E0#);
            pragma Assert ((V / 64) mod 64 = Byte (S, P + 1) mod 64);
            pragma Assert (V mod 64 = Byte (S, P + 2) mod 64);
            pragma Assert (S (P) = Char (16#E0# + V / 4096));
            pragma Assert (S (P + 1) = Char (16#80# + (V / 64) mod 64));
            pragma Assert (S (P + 2) = Char (16#80# + V mod 64));
            Code := V;
            Pos := P + 3;
         end if;

      elsif C0 in 16#F0# .. 16#F4#
        and then Is_Cont (S, P + 1) and then Is_Cont (S, P + 2)
        and then Is_Cont (S, P + 3)
      then
         V := (((C0 - 16#F0#) * 64 + Byte (S, P + 1) mod 64) * 64
               + Byte (S, P + 2) mod 64) * 64
              + Byte (S, P + 3) mod 64;
         if V in 16#1_0000# .. Max_Code then
            pragma Assert (V / 262_144 = C0 - 16#F0#);
            pragma Assert ((V / 4096) mod 64 = Byte (S, P + 1) mod 64);
            pragma Assert ((V / 64) mod 64 = Byte (S, P + 2) mod 64);
            pragma Assert (V mod 64 = Byte (S, P + 3) mod 64);
            pragma Assert (S (P) = Char (16#F0# + V / 262_144));
            pragma Assert (S (P + 1) = Char (16#80# + (V / 4096) mod 64));
            pragma Assert (S (P + 2) = Char (16#80# + (V / 64) mod 64));
            pragma Assert (S (P + 3) = Char (16#80# + V mod 64));
            Code := V;
            Pos := P + 4;
         end if;
      end if;
   end Decode;

   function Length (S : String) return Natural is
   begin
      if S'Length = 0 then
         return 0;
      end if;
      declare
         P : Positive := S'First;
         N : Natural := 0;
         C : Code_Point;
         pragma Warnings (Off, C);   --  only the length is wanted
      begin
         while P <= S'Last loop
            pragma Loop_Invariant (P in S'First .. S'Last);
            pragma Loop_Invariant (N <= P - S'First);
            pragma Loop_Variant (Increases => P);
            Decode (S, P, C);
            N := N + 1;
         end loop;
         return N;
      end;
   end Length;

end Prolog.Text;
