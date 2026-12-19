package body Prolog.Text is

   function Encode (Code : Natural) return String is
      function B (V : Natural) return Character is (Character'Val (V));
   begin
      if Code < 16#80# then
         return (1 => B (Code));
      elsif Code < 16#800# then
         return (B (16#C0# + Code / 64), B (16#80# + Code mod 64));
      elsif Code < 16#10000# then
         return (B (16#E0# + Code / 4096),
                 B (16#80# + (Code / 64) mod 64),
                 B (16#80# + Code mod 64));
      else
         return (B (16#F0# + Code / 262_144),
                 B (16#80# + (Code / 4096) mod 64),
                 B (16#80# + (Code / 64) mod 64),
                 B (16#80# + Code mod 64));
      end if;
   end Encode;

   procedure Decode (S : String; Pos : in out Positive; Code : out Natural) is
      C0 : constant Natural := Character'Pos (S (Pos));
      N  : Natural;
   begin
      if C0 < 16#80# then
         Code := C0;
         Pos := Pos + 1;
         return;
      elsif C0 >= 16#F0# then
         N := 3;
         Code := C0 mod 8;
      elsif C0 >= 16#E0# then
         N := 2;
         Code := C0 mod 16;
      elsif C0 >= 16#C0# then
         N := 1;
         Code := C0 mod 32;
      else
         Code := C0;
         Pos := Pos + 1;
         return;
      end if;
      if Pos + N > S'Last then
         Code := C0;
         Pos := Pos + 1;
         return;
      end if;
      for I in 1 .. N loop
         declare
            C : constant Natural := Character'Pos (S (Pos + I));
         begin
            if C / 64 /= 2 then
               Code := C0;
               Pos := Pos + 1;
               return;
            end if;
            Code := Code * 64 + C mod 64;
         end;
      end loop;
      Pos := Pos + N + 1;
   end Decode;

   function Length (S : String) return Natural is
      P : Positive := S'First;
      N : Natural := 0;
      C : Natural;
   begin
      while P <= S'Last loop
         Decode (S, P, C);
         N := N + 1;
      end loop;
      return N;
   end Length;

end Prolog.Text;
