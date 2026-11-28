library ieee;
use ieee.std_logic_1164.all;

entity spi_tx is
    port (
        -- Глобальний тактовий сигнал, від якого працює передавач.
        clk       : in  std_logic;
        -- Синхронне активне високим рівнем скидання передавача.
        reset     : in  std_logic;
        -- Команда одноразово завантажити tx_data у зсувний регістр.
        load      : in  std_logic;
        -- Байтові дані для передавання старшим бітом уперед.
        tx_data   : in  std_logic_vector(7 downto 0);
        -- Імпульс для зсуву даних після спадного фронту SCK.
        fall_tick : in  std_logic;
        -- Послідовний вихід даних, що відповідає старшому біту регістра.
        mosi      : out std_logic
    );
end entity spi_tx;

architecture rtl of spi_tx is
    -- Зберігає байт передавання; після кожного fall_tick наступний біт
    -- переміщується до старшого розряду, звідки його читає вихід MOSI.
    signal shift_reg : std_logic_vector(7 downto 0) := (others => '0');
begin
    mosi <= shift_reg(7);

    process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                shift_reg <= (others => '0');
            elsif load = '1' then
                shift_reg <= tx_data;
            elsif fall_tick = '1' then
                shift_reg <= shift_reg(6 downto 0) & '0';
            end if;
        end if;
    end process;
end architecture rtl;