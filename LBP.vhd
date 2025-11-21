-- LBP.vhd  (copia 1:1 con pipeline BRAM, sintetizable)
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity LBP is
    generic (
        WIDTH  : integer := 30;
        HEIGHT : integer := 30
    );
    port (
        clk         : in  std_logic;
        start_lbp   : in  std_logic;                      -- iniciar algoritmo
        addr_in     : out unsigned(17 downto 0);          -- dirección RAM de lectura (BRAM IN)
        data_in     : in  std_logic_vector(7 downto 0);   -- dato leído (válido 1 ciclo después)
        addr_out    : out unsigned(17 downto 0);          -- dirección RAM de escritura (BRAM OUT)
        data_out    : out std_logic_vector(7 downto 0);   -- dato a escribir
        we_out      : out std_logic;                      -- habilitar escritura en BRAM OUT
        done_lbp    : out std_logic                       -- fin
    );
end entity;

architecture Behavioral of LBP is
    ----------------------------------------------------------------------
    -- Constantes y funciones auxiliares
    ----------------------------------------------------------------------
    constant PIXELS : integer := WIDTH * HEIGHT;

    function u18(i : integer) return unsigned is
    begin
        return to_unsigned(i, 18);
    end function;

    ----------------------------------------------------------------------
    -- FSM
    ----------------------------------------------------------------------
    type state_t is (S_IDLE, S_PRIME, S_RUN, S_FLUSH, S_DONE);
    signal st : state_t := S_IDLE;

    ----------------------------------------------------------------------
    -- Registros de pipeline
    ----------------------------------------------------------------------
    signal idx          : integer range 0 to PIXELS-1 := 0;           -- índice de lectura en curso
    signal prev_addr    : unsigned(17 downto 0) := (others => '0');   -- dirección asociada al dato previo
    signal prev_data    : std_logic_vector(7 downto 0) := (others => '0'); -- dato previo (válido)
    signal have_prev    : std_logic := '0';                           -- indica si prev_data es válido

begin
    process(clk)
    begin
        if rising_edge(clk) then
            -- valores por defecto cada ciclo
            we_out   <= '0';
            done_lbp <= '0';

            case st is
                ------------------------------------------------------------------
                -- Espera de arranque
                ------------------------------------------------------------------
                when S_IDLE =>
                    if start_lbp = '1' then
                        idx       <= 0;
                        addr_in   <= u18(0);     -- emito primera dirección de lectura
                        have_prev <= '0';
                        st        <= S_PRIME;    -- un ciclo para "precargar" BRAM
                    end if;

                ------------------------------------------------------------------
                -- PRIMER ciclo de latencia de BRAM (no se escribe aún)
                ------------------------------------------------------------------
                when S_PRIME =>
                    -- El dato correspondiente a addr_in=0 entra por data_in en este ciclo.
                    -- Lo guardamos como "previo", pero todavía no podemos escribirlo.
                    prev_addr <= u18(0);
                    prev_data <= data_in;
                    have_prev <= '1';

                    -- Emito la siguiente dirección de lectura (si existe)
                    if idx < PIXELS-1 then
                        idx     <= idx + 1;
                        addr_in <= u18(idx + 1);
                        st      <= S_RUN;
                    else
                        -- Imagen de un solo píxel (caso patológico)
                        st      <= S_FLUSH;
                    end if;

                ------------------------------------------------------------------
                -- Bucle principal: cada ciclo escribo el dato previo
                -- y emito la siguiente dirección de lectura
                ------------------------------------------------------------------
                when S_RUN =>
                    -- 1) Escribo en BRAM OUT el dato previo (válido)
                    if have_prev = '1' then
                        addr_out <= prev_addr;
                        data_out <= prev_data;
                        we_out   <= '1';
                    end if;

                    -- 2) Capturo el dato recién llegado de BRAM IN (para el próximo ciclo)
                    prev_addr <= u18(idx);
                    prev_data <= data_in;
                    have_prev <= '1';

                    -- 3) Emito siguiente dirección o paso a FLUSH si ya no hay más lecturas
                    if idx < PIXELS-1 then
                        idx     <= idx + 1;
                        addr_in <= u18(idx + 1);
                        -- sigo en S_RUN
                    else
                        -- Ya pedí el último dato; a partir del próximo ciclo no habrá nuevas lecturas.
                        st      <= S_FLUSH;
                    end if;

                ------------------------------------------------------------------
                -- Vaciar el pipeline: queda un dato previo por escribir
                ------------------------------------------------------------------
                when S_FLUSH =>
                    -- Escribo el último dato válido pendiente
                    if have_prev = '1' then
                        addr_out <= prev_addr;
                        data_out <= prev_data;
                        we_out   <= '1';
                        have_prev <= '0';           -- ya lo vacié
                        st        <= S_DONE;
                    else
                        st        <= S_DONE;
                    end if;

                ------------------------------------------------------------------
                -- Fin
                ------------------------------------------------------------------
                when S_DONE =>
                    done_lbp <= '1';
                    -- permanecemos aquí hasta el próximo start_lbp

                when others =>
                    st <= S_IDLE;
            end case;
        end if;
    end process;

end architecture;
