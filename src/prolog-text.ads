--  UTF-8 helpers. Atom names are stored as UTF-8 bytes; code lists and
--  char lists work in Unicode code points.
--
--  SPARK: proved free of run-time errors, and Decode is proved to be the
--  inverse of Encode (every multi-byte sequence it accepts is exactly the
--  encoding of the code point it returns).
package Prolog.Text with Pure, SPARK_Mode is

   Max_Code : constant := 16#10FFFF#;
   subtype Code_Point is Natural range 0 .. Max_Code;

   function Byte (S : String; I : Positive) return Natural is
     (Character'Pos (S (I)))
     with Pre => I in S'Range;

   function Encoded_Length (Code : Code_Point) return Positive is
     (if Code < 16#80# then 1
      elsif Code < 16#800# then 2
      elsif Code < 16#1_0000# then 3
      else 4)
     with Post => Encoded_Length'Result in 1 .. 4;

   function Char (V : Natural) return Character is (Character'Val (V))
     with Pre => V <= 255;

   function Encode (Code : Code_Point) return String is
     (if Code < 16#80# then
        (1 => Char (Code))
      elsif Code < 16#800# then
        (Char (16#C0# + Code / 64), Char (16#80# + Code mod 64))
      elsif Code < 16#1_0000# then
        (Char (16#E0# + Code / 4096),
         Char (16#80# + (Code / 64) mod 64),
         Char (16#80# + Code mod 64))
      else
        (Char (16#F0# + Code / 262_144),
         Char (16#80# + (Code / 4096) mod 64),
         Char (16#80# + (Code / 64) mod 64),
         Char (16#80# + Code mod 64)))
     with Post => Encode'Result'First = 1
                  and then Encode'Result'Length = Encoded_Length (Code);

   procedure Decode (S : String; Pos : in out Positive; Code : out Code_Point)
     with Pre  => Pos in S'Range and then S'Last < Positive'Last,
          Post => Pos in Pos'Old + 1 .. S'Last + 1
                  and then
                  ((Pos = Pos'Old + 1 and then Code = Byte (S, Pos'Old))
                   or else
                   (Encoded_Length (Code) > 1
                    and then Pos = Pos'Old + Encoded_Length (Code)
                    and then S (Pos'Old .. Pos - 1) = Encode (Code)));
   --  Read the code point starting at S (Pos) and advance Pos past it.
   --  A byte that does not start a well-formed sequence (a stray
   --  continuation byte, a truncated or overlong sequence, or a value past
   --  U+10FFFF) decodes as itself, one byte at a time.

   function Length (S : String) return Natural
     with Pre  => S'Last < Positive'Last,
          Post => Length'Result <= S'Length;
   --  Number of code points.

end Prolog.Text;
