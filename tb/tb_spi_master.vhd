library ieee;
use ieee.std_logic_1164.all;
use std.env.all;

entity tb_spi_master is
end entity tb_spi_master;

architecture simulation of tb_spi_master is
    -- Період тактового сигналу відповідає частоті 12 МГц.
    constant CLK_PERIOD : time := 83333 ps;

    -- Сигнали підключення тестбенча до SPI master.
    signal clk      : std_logic := '0';
    signal reset    : std_logic := '1';
    signal start    : std_logic := '0';
    signal tx_data  : std_logic_vector(7 downto 0) := (others => '0');
    signal miso     : std_logic := '0';
    signal sck      : std_logic;
    signal mosi     : std_logic;
    signal ss_n     : std_logic;
    signal rx_data  : std_logic_vector(7 downto 0);
    signal rx_valid : std_logic;
    signal busy     : std_logic;
    signal done     : std_logic;

    -- Байти для моделі Slave та останній байт, зібраний нею з MOSI.
    signal slave_tx_byte : std_logic_vector(7 downto 0) := (others => '0');
    signal slave_rx_byte : std_logic_vector(7 downto 0) := (others => '0');

    -- Кількість побачених імпульсів rx_valid і байт, захоплений на цьому імпульсі.
    signal rx_valid_count    : natural := 0;
    signal rx_data_captured  : std_logic_vector(7 downto 0) := (others => '0');
begin
    dut : entity work.spi_master
        generic map (
            CLK_DIV => 6
        )
        port map (
            clk      => clk,
            reset    => reset,
            start    => start,
            tx_data  => tx_data,
            miso     => miso,
            sck      => sck,
            mosi     => mosi,
            ss_n     => ss_n,
            rx_data  => rx_data,
            rx_valid => rx_valid,
            busy     => busy,
            done     => done
        );

    -- Генерує тактовий сигнал з періодом 83333 пс.
    clock_driver : process
    begin
        loop
            clk <= '0';
            wait for CLK_PERIOD / 2;
            clk <= '1';
            wait for CLK_PERIOD / 2;
        end loop;
    end process;

    -- Зберігає прийнятий master-ом байт саме після появи rx_valid.
    rx_monitor : process (clk)
    begin
        if rising_edge(clk) then
            if reset = '1' then
                rx_valid_count   <= 0;
                rx_data_captured <= (others => '0');
            elsif rx_valid = '1' then
                rx_valid_count   <= rx_valid_count + 1;
                rx_data_captured <= rx_data;
            end if;
        end if;
    end process;

    -- Slave виставляє MSB на MISO при виборі, змінює його на SCK↓,
    -- а на кожному SCK↑ зсуває MOSI у свій приймальний регістр.
    slave_model : process
        variable tx_shift : std_logic_vector(7 downto 0);
        variable rx_shift : std_logic_vector(7 downto 0);
    begin
        miso <= '0';

        loop
            wait until ss_n = '0';
            tx_shift := slave_tx_byte;
            rx_shift := (others => '0');
            miso <= tx_shift(7);

            for bit_index in 0 to 7 loop
                wait until rising_edge(sck);
                rx_shift := rx_shift(6 downto 0) & mosi;

                wait until falling_edge(sck);
                tx_shift := tx_shift(6 downto 0) & '0';
                miso <= tx_shift(7);
            end loop;

            slave_rx_byte <= rx_shift;
            wait until ss_n = '1';
        end loop;
    end process;

    -- Виконує дві послідовні транзакції та перевіряє обидва напрямки передавання.
    stimulus : process
    begin
        -- Утримує reset активним чотири такти, а потім знімає його на спаді clk.
        reset <= '1';
        for cycle_index in 1 to 4 loop
            wait until rising_edge(clk);
        end loop;
        wait until falling_edge(clk);
        reset <= '0';

        -- Перша транзакція: master надсилає A5, а slave відповідає 3C.
        tx_data       <= x"A5";
        slave_tx_byte <= x"3C";
        wait until falling_edge(clk);
        start <= '1';
        wait until falling_edge(clk);
        start <= '0';

        wait until rx_valid_count = 1;
        wait until done = '1';

        assert rx_valid_count = 1
            report "First transaction: expected rx_valid pulse was not observed."
            severity error;
        assert slave_rx_byte = x"A5"
            report "First transaction: Slave received a byte other than A5."
            severity error;
        assert rx_data_captured = x"3C"
            report "First transaction: Master received a byte other than 3C."
            severity error;
        if slave_rx_byte = x"A5" and rx_data_captured = x"3C" then
            report "First SPI transaction passed: Slave received A5, Master received 3C."
                severity note;
        end if;

        -- Пауза кілька тактів перед наступним start.
        for pause_cycle in 1 to 3 loop
            wait until rising_edge(clk);
        end loop;

        -- Друга транзакція: master надсилає 5A, а slave відповідає C3.
        tx_data       <= x"5A";
        slave_tx_byte <= x"C3";
        wait until falling_edge(clk);
        start <= '1';
        wait until falling_edge(clk);
        start <= '0';

        wait until rx_valid_count = 2;
        wait until done = '1';

        assert rx_valid_count = 2
            report "Second transaction: expected rx_valid pulse was not observed."
            severity error;
        assert slave_rx_byte = x"5A"
            report "Second transaction: Slave received a byte other than 5A."
            severity error;
        assert rx_data_captured = x"C3"
            report "Second transaction: Master received a byte other than C3."
            severity error;
        if slave_rx_byte = x"5A" and rx_data_captured = x"C3" then
            report "Second SPI transaction passed: Slave received 5A, Master received C3."
                severity note;
        end if;

        report "All SPI master checks completed." severity note;
        finish;
        wait;
    end process;

    -- Завершує тест із помилкою, якщо він завис довше за відведений час.
    timeout_watchdog : process
    begin
        wait for 200 us;
        report "Timeout: simulation did not finish" severity failure;
        wait;
    end process;
end architecture simulation;