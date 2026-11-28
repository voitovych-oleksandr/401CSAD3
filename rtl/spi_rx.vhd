library ieee;
use ieee.std_logic_1164.all;

entity spi_rx is
    port (
        -- Глобальний тактовий сигнал, від якого працює приймач.
        clk       : in  std_logic;
        -- Синхронне активне високим рівнем скидання приймача.
        reset     : in  std_logic;
        -- Імпульс вибірки MISO на кожному висхідному фронті SCK.
        rise_tick : in  std_logic;
        -- Послідовний вхід даних, що вибирається на rise_tick.
        miso      : in  std_logic;
        -- Останній повністю прийнятий байт, старший біт якого прийшов першим.
        rx_data   : out std_logic_vector(7 downto 0);
        -- Однотактний імпульс після приймання восьмого біта.
        rx_valid  : out std_logic
    );
end entity spi_rx;

architecture rtl of spi_rx is
    -- Накопичує послідовні біти; кожна вибірка зсуває попередні біти вліво.
    signal shift_reg : std_logic_vector(7 downto 0) := (others => '0');
    -- Кількість уже прийнятих бітів поточного байта, від нуля до семи.
    signal sample_count : natural range 0 to 7 := 0;
    -- Зареєстрована копія останнього завершеного байта для виходу rx_data.
    signal rx_data_reg : std_logic_vector(7 downto 0) := (others => '0');
    -- Однотактний зареєстрований індикатор завершення приймання байта.
    signal rx_valid_reg : std_logic := '0';
begin
    rx_data  <= rx_data_reg;
    rx_valid <= rx_valid_reg;

    process (clk)
        variable shifted_data : std_logic_vector(7 downto 0);
    begin
        if rising_edge(clk) then
            if reset = '1' then
                shift_reg     <= (others => '0');
                sample_count  <= 0;
                rx_data_reg   <= (others => '0');
                rx_valid_reg  <= '0';
            else
                rx_valid_reg <= '0';

                if rise_tick = '1' then
                    shifted_data := shift_reg(6 downto 0) & miso;
                    shift_reg <= shifted_data;

                    if sample_count = 7 then
                        rx_data_reg  <= shifted_data;
                        rx_valid_reg <= '1';
                        sample_count <= 0;
                    else
                        sample_count <= sample_count + 1;
                    end if;
                end if;
            end if;
        end if;
    end process;
end architecture rtl;