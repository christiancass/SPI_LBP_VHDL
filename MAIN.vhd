library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity MAIN is
    port (
        sclk    : in  std_logic;
        mosi    : in  std_logic;
        miso    : out std_logic
    );
end MAIN;

architecture rtl of MAIN is
    ----------------------------------------------------------------------
    -- Constantes
    ----------------------------------------------------------------------
    constant IMG_W       : integer := 30;
    constant IMG_PIXELS  : integer := IMG_W * IMG_W;                    -- 900
    constant LAST_ADDR10 : unsigned(9 downto 0) := to_unsigned(IMG_PIXELS - 1, 10);

    ----------------------------------------------------------------------
    -- Señales SPI
    ----------------------------------------------------------------------
    signal data_spi        : std_logic_vector(7 downto 0);
    signal cambio_sig      : std_logic;
    signal addrs_spi       : unsigned(9 downto 0);
    signal tx_done_sig     : std_logic;
    signal byte_out_data   : std_logic_vector(7 downto 0);
    signal load_byte       : std_logic := '0';

    ----------------------------------------------------------------------
    -- BRAM IN (imagen original) con MUX de dirección
    ----------------------------------------------------------------------
    signal we_bram         : std_logic := '0';
    signal addr_bram_wr    : unsigned(17 downto 0); -- escribe SPI
    signal addr_bram_rd    : unsigned(17 downto 0); -- lee LBP
    signal addr_bram_mux   : unsigned(17 downto 0);
    signal data_out_bram   : std_logic_vector(7 downto 0);

    ----------------------------------------------------------------------
    -- LBP
    ----------------------------------------------------------------------
    signal start_lbp       : std_logic := '0';
    signal addr_in_lbp     : unsigned(17 downto 0);
    signal addr_out_lbp    : unsigned(17 downto 0);
    signal data_out_lbp    : std_logic_vector(7 downto 0);
    signal we_bram_out_wr  : std_logic;
    signal done_lbp        : std_logic;

    ----------------------------------------------------------------------
    -- BRAM OUT (resultado) con MUX de dirección
    ----------------------------------------------------------------------
    signal bram_out_addr_wr  : unsigned(17 downto 0);
    signal bram_out_addr_rd  : unsigned(17 downto 0);
    signal bram_out_addr_mux : unsigned(17 downto 0);
    signal data_out_bram_out : std_logic_vector(7 downto 0);

    ----------------------------------------------------------------------
    -- FSM principal
    ----------------------------------------------------------------------
    type main_state_type is (RECEIVING, PROCESSING_LBP, SENDING);
    signal main_state : main_state_type := RECEIVING;

    -- Envío por MISO
    signal send_addr : unsigned(17 downto 0) := (others => '0');
    signal req_load  : std_logic := '0';  -- petición sostenida hasta tx_done

begin
    ----------------------------------------------------------------------
    -- Instancia SPI
    ----------------------------------------------------------------------
    spi_inst : entity work.SPI_MODULE
        port map (
            sclk          => sclk,
            mosi          => mosi,
            miso          => miso,
            salida        => data_spi,
            cambio        => cambio_sig,
            addrs         => addrs_spi,
            byte_out_data => byte_out_data,
            load_byte     => load_byte,
            tx_done       => tx_done_sig
        );

    ----------------------------------------------------------------------
    -- BRAM IN: MUX de dirección (RECEIVING usa SPI; PROCESS/SENDING usa LBP)
    ----------------------------------------------------------------------
    addr_bram_wr <= resize(addrs_spi, 18);
    addr_bram_rd <= addr_in_lbp;

    process(main_state, addr_bram_wr, addr_bram_rd)
    begin
        case main_state is
            when RECEIVING      => addr_bram_mux <= addr_bram_wr;
            when PROCESSING_LBP => addr_bram_mux <= addr_bram_rd;
            when SENDING        => addr_bram_mux <= addr_bram_rd; -- seguro
            when others         => addr_bram_mux <= (others => '0');
        end case;
    end process;

    bram_in_inst : entity work.BRAM
        port map (
            clk      => sclk,
            addr     => addr_bram_mux,
            we       => we_bram,
            data_in  => data_spi,
            data_out => data_out_bram
        );

    ----------------------------------------------------------------------
    -- LBP
    ----------------------------------------------------------------------
    lbp_inst : entity work.LBP
        port map (
            clk       => sclk,
            start_lbp => start_lbp,
            addr_in   => addr_in_lbp,
            data_in   => data_out_bram,
            addr_out  => addr_out_lbp,
            data_out  => data_out_lbp,
            we_out    => we_bram_out_wr,
            done_lbp  => done_lbp
        );

    ----------------------------------------------------------------------
    -- BRAM OUT: MUX de dirección (PROCESS escribe; SENDING lee)
    ----------------------------------------------------------------------
    bram_out_addr_wr <= addr_out_lbp;
    bram_out_addr_rd <= send_addr;

    with main_state select
        bram_out_addr_mux <= bram_out_addr_wr when PROCESSING_LBP,
                             bram_out_addr_rd when SENDING,
                             bram_out_addr_wr when others;

    bram_out_inst : entity work.BRAM_OUT
        port map (
            clk      => sclk,
            addr     => bram_out_addr_mux,
            we       => we_bram_out_wr,
            data_in  => data_out_lbp,
            data_out => data_out_bram_out
        );

    ----------------------------------------------------------------------
    -- Control principal
    ----------------------------------------------------------------------
    process(sclk)
    begin
        if rising_edge(sclk) then
            case main_state is
                ------------------------------------------------------------------
                -- 1) Recepción SPI → BRAM IN
                ------------------------------------------------------------------
                when RECEIVING =>
                    -- Escribe en BRAM IN cuando llega un byte completo del SPI
                    if cambio_sig = '1' then
                        we_bram <= '1';
                    else
                        we_bram <= '0';
                    end if;

                    -- Cuando se recibe el último byte (0..899)
                    if addrs_spi = LAST_ADDR10 then
                        start_lbp  <= '1';   -- pulso de arranque LBP
                        we_bram    <= '0';
                        main_state <= PROCESSING_LBP;
                    end if;

                ------------------------------------------------------------------
                -- 2) Procesamiento LBP → BRAM OUT
                ------------------------------------------------------------------
                when PROCESSING_LBP =>
                    start_lbp <= '0';         -- limpiar el pulso
                    if done_lbp = '1' then
                        -- Preparar envío
                        send_addr <= (others => '0');
                        req_load  <= '0';
                        load_byte <= '0';
                        -- Primer dato: BRAM_OUT es síncrona; el dato al cambiar send_addr
                        -- estará disponible un ciclo después, por eso pedimos con req_load.
                        main_state <= SENDING;
                    end if;

                ------------------------------------------------------------------
                -- 3) Envío por MISO desde BRAM OUT con handshake a tx_done
                ------------------------------------------------------------------
                when SENDING =>
                    -- Si no hay petición vigente y quedan bytes, solicita cargar
                    if req_load = '0' and (to_integer(send_addr) < IMG_PIXELS) then
                        -- A esta altura bram_out_addr_mux = send_addr, y
                        -- data_out_bram_out se estabiliza (BRAM síncrona) en el ciclo siguiente.
                        byte_out_data <= data_out_bram_out;
                        req_load      <= '1';   -- mantener hasta ver tx_done_sig = '1'
                    end if;

                    -- Handshake con SPI: cargar justo cuando bit_cnt = 0 (tx_done = '1')
                    if req_load = '1' then
                        load_byte <= '1';       -- mantener '1' hasta tx_done
                        if tx_done_sig = '1' then
                            -- SPI capturará byte_out_data en este ciclo (bit_cnt=0)
                            load_byte <= '0';   -- soltar pulso
                            req_load  <= '0';
                            send_addr <= send_addr + 1;  -- próximo byte
                        end if;
                    else
                        load_byte <= '0';
                    end if;

                    -- (Opcional) Podrías volver a RECEIVING cuando send_addr = 900 si quieres lazo continuo.

                when others =>
                    main_state <= RECEIVING;
            end case;
        end if;
    end process;

end rtl;
