library IEEE;
use IEEE.STD_LOGIC_1164.ALL;
use IEEE.NUMERIC_STD.ALL;

entity SPI_MODULE is
    port (
        sclk         : in std_logic;
        mosi         : in std_logic;
        miso         : out std_logic;
        salida       : out std_logic_vector(7 downto 0);
        cambio       : out std_logic;
        addrs        : out unsigned(9 downto 0);
        byte_out_data: in  std_logic_vector(7 downto 0);
        load_byte    : in  std_logic;
        tx_done      : out std_logic              -- NUEVO: indica fin de byte transmitido
    );
end SPI_MODULE;

architecture Behavioral of SPI_MODULE is

    type state_type is (INICIO, RECIBIENDO, FIN);
    type desplazador is (ESPERAR, AUMENTAR_ADDRS);

    signal desplazador_M : desplazador := ESPERAR;
    signal state         : state_type := INICIO;
    signal contador      : natural range 0 to 7 := 0;
    signal aux           : std_logic_vector(7 downto 0) := (others => '0');
    signal cambio_reg    : std_logic := '0';
    signal addrs_reg     : unsigned(9 downto 0) := (others => '0');

    -- Transmisión
    signal byte_out      : std_logic_vector(7 downto 0) := (others => '0');
    signal bit_cnt       : integer range 0 to 7 := 7;
    signal tx_done_reg   : std_logic := '0';

begin

    salida  <= aux;
    cambio  <= cambio_reg;
    addrs   <= addrs_reg;
    miso    <= byte_out(bit_cnt);
    tx_done <= tx_done_reg;

    process(sclk)
    begin
        if rising_edge(sclk) then
            -- Recepción
            case state is
                when INICIO =>
                    cambio_reg <= '0';
                    state <= RECIBIENDO;

                when RECIBIENDO =>
                    aux(7 downto 1) <= aux(6 downto 0);
                    aux(0) <= mosi;
                    if contador = 7 then
                        contador <= 0;
                        state <= FIN;
                    else
                        contador <= contador + 1;
                    end if;

                when FIN =>
                    cambio_reg <= '1';
                    state <= INICIO;

                when others =>
                    state <= INICIO;
            end case;

            -- Dirección
            case desplazador_M is
                when ESPERAR =>
                    if cambio_reg = '1' then
                        desplazador_M <= AUMENTAR_ADDRS;
                    end if;
                when AUMENTAR_ADDRS =>
                    addrs_reg <= addrs_reg + 1;
                    desplazador_M <= ESPERAR;
            end case;

            -- Transmisión MISO
            if bit_cnt = 0 then
                bit_cnt <= 7;
                tx_done_reg <= '1';  -- marcar fin de byte
                if load_byte = '1' then
                    byte_out <= byte_out_data;
                end if;
            else
                bit_cnt <= bit_cnt -1;
                tx_done_reg <= '0';
            end if;

        end if;
    end process;

end Behavioral;


