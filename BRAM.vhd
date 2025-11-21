--RAM
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity BRAM is
    port (
        clk      : in  std_logic;
        addr     : in  unsigned(17 downto 0);  -- 10 bits para direccionar hasta 1024 posiciones
        we       : in  std_logic;
        data_in  : in  std_logic_vector(7 downto 0);
        data_out : out std_logic_vector(7 downto 0)
    );
end entity;

architecture rtl of BRAM is
    constant DEPTH : integer := 900;

    type ram_type is array(0 to DEPTH-1) of std_logic_vector(7 downto 0);

    signal ram : ram_type := (others => (others => '0'));

    -- Forzar inferencia de BRAM y modo write-first
    attribute ram_style : string;
    attribute ram_style of ram : signal is "block";

    attribute ram_mode : string;
    attribute ram_mode of ram : signal is "write_first";

begin
    process(clk)
    begin
        if rising_edge(clk) then
            if we = '1' then
                ram(to_integer(addr)) <= data_in;
            end if;
            data_out <= ram(to_integer(addr));
        end if;
    end process;
end architecture;




