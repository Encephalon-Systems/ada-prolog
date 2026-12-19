--  UTF-8 helpers. Atom names are stored as UTF-8 bytes; code lists and
--  char lists work in Unicode code points.
package Prolog.Text with Pure is

   Max_Code : constant := 16#10FFFF#;

   function Encode (Code : Natural) return String;

   procedure Decode (S : String; Pos : in out Positive; Code : out Natural);
   --  Read the code point starting at S (Pos) and advance Pos past it.
   --  Malformed bytes decode as themselves, one byte at a time.

   function Length (S : String) return Natural;
   --  Number of code points.

end Prolog.Text;
