-- tb_MAIN.vhd  (testbench completo, VHDL-93 compatible)

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_MAIN is
end entity;

architecture sim of tb_MAIN is
    -- Señales DUT
    signal sclk : std_logic := '0';
    signal mosi : std_logic := '0';
    signal miso : std_logic;

    -- Parámetros de simulación
    constant TCLK       : time   := 5 ns;   -- 200 MHz
    constant IMG_W      : integer := 30;
    constant IMG_PIXELS : integer := IMG_W * IMG_W; -- 900

    -- Buffer de recepción (para inspección en waveform)
    type byte_arr is array (0 to IMG_PIXELS-1) of std_logic_vector(7 downto 0);
    signal rx_bytes : byte_arr := (others => (others => '0'));

    ----------------------------------------------------------------------
    -- Procedimiento: enviar un byte por SPI (MSB primero)
    ----------------------------------------------------------------------
    procedure spi_send_byte(
        signal clk    : in  std_logic;
        signal mosi_s : out std_logic;
        b             : std_logic_vector
    ) is
    begin
        for i in 7 downto 0 loop
            mosi_s <= b(i);
            wait until rising_edge(clk);
        end loop;
    end procedure;
begin
    ----------------------------------------------------------------------
    -- DUT
    ----------------------------------------------------------------------
    dut: entity work.MAIN
        port map (
            sclk => sclk,
            mosi => mosi,
            miso => miso
        );

    ----------------------------------------------------------------------
    -- Reloj
    ----------------------------------------------------------------------
    clk_proc : process
    begin
        sclk <= '0'; wait for TCLK/2;
        sclk <= '1'; wait for TCLK/2;
    end process;

    ----------------------------------------------------------------------
    -- Estímulos
    ----------------------------------------------------------------------
    stim_proc : process
        variable txb   : std_logic_vector(7 downto 0);
        -- Variables para capturar por MISO (evita problemas de actualización de señales)
        variable v_cnt  : integer := 0;
        variable v_byte : std_logic_vector(7 downto 0) := (others => '0');
        variable v_idx  : integer := 0;
        variable v_val  : integer;
    begin
        ------------------------------------------------------------------
        -- 1) Espera inicial y transmisión SPI de 900 bytes (0..255 repetido)
        ------------------------------------------------------------------
        wait for 400 ns;

        for addr in 0 to IMG_PIXELS-1 loop
            txb := std_logic_vector(to_unsigned(addr mod 256, 8));
            spi_send_byte(sclk, mosi, txb);
        end loop;

        ------------------------------------------------------------------
        -- 2) Margen para procesamiento LBP y preparación de envío MISO
        --    (36 us entrada + ~2 us proceso + margen) → 80 us es suficiente
        ------------------------------------------------------------------
        wait for 80 us;
        report ">>> INICIO CAPTURA MISO" severity note;

        ------------------------------------------------------------------
        -- 3) Captura de 900 bytes por MISO (usando variables)
        ------------------------------------------------------------------
        v_cnt := 0;
        v_idx := 0;
        v_byte := (others => '0');
        rx_bytes <= (others => (others => '0'));

        while v_idx < IMG_PIXELS loop
            wait until rising_edge(sclk);

            -- El SPI_MODULE saca MSB primero: bit 7..0
            v_byte(7 - v_cnt) := miso;

            if v_cnt = 7 then
                -- Cierre de byte
                rx_bytes(v_idx) <= v_byte;

                -- (Opcional) Imprime valores en el log
                v_val := to_integer(unsigned(v_byte));
                report "rx[" & integer'image(v_idx) & "]=" & integer'image(v_val) severity note;

                -- Siguiente
                v_cnt := 0;
                v_idx := v_idx + 1;
            else
                v_cnt := v_cnt + 1;
            end if;
        end loop;

        ------------------------------------------------------------------
        -- 4) Verificación simple (con el LBP de copia 1:1)
        ------------------------------------------------------------------
        for i in 0 to IMG_PIXELS-1 loop
            assert rx_bytes(i) = std_logic_vector(to_unsigned(i mod 256, 8))
            report "Mismatch en byte " & integer'image(i)
            severity error;
        end loop;

        assert false report "TB completed OK" severity note;
        wait;
    end process;

end architecture;
