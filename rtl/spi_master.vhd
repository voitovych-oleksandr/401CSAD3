library ieee;
use ieee.std_logic_1164.all;

entity spi_master is
    generic (
        -- Кількість тактів clk в одному півперіоді SCK; мінімум один такт.
        CLK_DIV : positive := 6
    );
    port (
        -- Глобальний тактовий сигнал master-модуля.
        clk      : in  std_logic;
        -- Синхронне активне високим рівнем скидання всього master-модуля.
        reset    : in  std_logic;
        -- Однотактна команда почати передавання, коли master не зайнятий.
        start    : in  std_logic;
        -- Байтові дані для передавання старшим бітом уперед.
        tx_data  : in  std_logic_vector(7 downto 0);
        -- Послідовні дані від SPI-пристрою, що вибираються на висхідному фронті.
        miso     : in  std_logic;
        -- Тактовий сигнал SPI режиму 0: у спокої низький рівень.
        sck      : out std_logic;
        -- Послідовні дані до SPI-пристрою, старший біт передається першим.
        mosi     : out std_logic;
        -- Вибір SPI-пристрою, активний низьким рівнем.
        ss_n     : out std_logic;
        -- Останній прийнятий байт, оновлений після восьмої вибірки MISO.
        rx_data  : out std_logic_vector(7 downto 0);
        -- Однотактний імпульс, що позначає готовність rx_data.
        rx_valid : out std_logic;
        -- Піднімається на такт після start і залишається високим до завершення транзакції.
        busy     : out std_logic;
        -- Однотактний імпульс після підняття ss_n наприкінці транзакції.
        done     : out std_logic
    );
end entity spi_master;

architecture rtl of spi_master is
    -- Стани керують очікуванням, стартовою паузою, передаванням і завершенням.
    type state_t is (
        S_IDLE,     -- Очікування start; SCK низький, SS неактивний.
        S_START,    -- SS активний; очікування першого rise_tick перед передаванням.
        S_TRANSFER, -- Передавання восьми бітів із вибіркою на фронті та зсувом на спаді.
        S_STOP      -- Очікування додаткового півперіоду перед деактивацією SS.
    );

    -- Поточний стан автомата керування SPI-транзакцією.
    signal state : state_t := S_IDLE;
    -- Лічильник тактів clk для формування півперіоду тривалістю CLK_DIV.
    signal divider_count : natural range 0 to CLK_DIV - 1 := 0;
    -- Ознака того, який імпульс має сформувати дільник наступним: фронт чи спад.
    signal next_tick_is_rise : std_logic := '1';
    -- Кількість уже сформованих висхідних фронтів поточного байта.
    signal bit_count : natural range 0 to 8 := 0;
    -- Зареєстрований рівень SPI-такту; змінюється лише в тактових подіях FSM.
    signal sck_reg : std_logic := '0';
    -- Зареєстрований вибір пристрою: '0' активує SS, '1' його деактивує.
    signal ss_n_reg : std_logic := '1';
    -- Зареєстрований імпульс завершення транзакції.
    signal done_reg : std_logic := '0';
    -- Імпульс вибірки, активний на такті clk, де має статися висхідний фронт SCK.
    signal rise_tick : std_logic;
    -- Імпульс вибірки RX, заблокований у S_STOP, де rise_tick лише завершує транзакцію.
    signal rx_rise_tick : std_logic;
    -- Імпульс зсуву передавача, активний на такті clk спадного фронту SCK.
    signal fall_tick : std_logic;
    -- Команда завантажити передавач у момент прийняття start.
    signal tx_load : std_logic;
    -- Внутрішня лінія MOSI, керована підлеглим модулем spi_tx.
    signal tx_mosi : std_logic;
begin
    -- Tick виникає на межі півперіоду; фаза забезпечує чергування фронту й спаду.
    rise_tick <= '1' when state /= S_IDLE and
                          divider_count = CLK_DIV - 1 and
                          next_tick_is_rise = '1' else '0';
    fall_tick <= '1' when state /= S_IDLE and
                          divider_count = CLK_DIV - 1 and
                          next_tick_is_rise = '0' else '0';
    rx_rise_tick <= rise_tick when state = S_START or state = S_TRANSFER else '0';

    -- Завантаження відбувається в тому самому такті, коли FSM приймає start.
    tx_load <= '1' when state = S_IDLE and start = '1' else '0';

    sck  <= sck_reg;
    ss_n <= ss_n_reg;
    mosi <= tx_mosi;
    busy <= '0' when state = S_IDLE else '1';
    done <= done_reg;

    transmitter : entity work.spi_tx
        port map (
            clk       => clk,
            reset     => reset,
            load      => tx_load,
            tx_data   => tx_data,
            fall_tick => fall_tick,
            mosi      => tx_mosi
        );

    receiver : entity work.spi_rx
        port map (
            clk       => clk,
            reset     => reset,
            rise_tick => rx_rise_tick,
            miso      => miso,
            rx_data   => rx_data,
            rx_valid  => rx_valid
        );

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                state             <= S_IDLE;
                divider_count     <= 0;
                next_tick_is_rise <= '1';
                bit_count         <= 0;
                sck_reg           <= '0';
                ss_n_reg          <= '1';
                done_reg          <= '0';
            else
                done_reg <= '0';

                if state = S_IDLE then
                    divider_count     <= 0;
                    next_tick_is_rise <= '1';
                elsif divider_count = CLK_DIV - 1 then
                    divider_count     <= 0;
                    next_tick_is_rise <= not next_tick_is_rise;
                else
                    divider_count <= divider_count + 1;
                end if;

                case state is
                    when S_IDLE =>
                        sck_reg  <= '0';
                        ss_n_reg <= '1';
                        bit_count <= 0;

                        if start = '1' then
                            ss_n_reg <= '0';
                            state    <= S_START;
                        end if;

                    when S_START =>
                        if rise_tick = '1' then
                            sck_reg  <= '1';
                            bit_count <= 1;
                            state    <= S_TRANSFER;
                        end if;

                    when S_TRANSFER =>
                        if rise_tick = '1' then
                            sck_reg <= '1';
                            if bit_count < 8 then
                                bit_count <= bit_count + 1;
                            end if;
                        elsif fall_tick = '1' then
                            sck_reg <= '0';
                            if bit_count = 8 then
                                state <= S_STOP;
                            end if;
                        end if;

                    when S_STOP =>
                        sck_reg <= '0';
                        if rise_tick = '1' then
                            ss_n_reg <= '1';
                            done_reg <= '1';
                            state    <= S_IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process;
end architecture rtl;