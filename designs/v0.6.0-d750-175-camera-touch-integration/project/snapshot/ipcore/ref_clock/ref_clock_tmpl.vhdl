-- Created by IP Generator (Version 2025.2 build 211867)
-- Instantiation Template
--
-- Insert the following codes into your VHDL file.
--   * Change the_instance_name to your own instance name.
--   * Change the net names in the port map.


COMPONENT ref_clock
  PORT (
    clkout0 : OUT STD_LOGIC;  -- 125.00000000MHz
    lock : OUT STD_LOGIC;
    clkin1 : IN STD_LOGIC  -- 125.00000000MHz
  );
END COMPONENT;


the_instance_name : ref_clock
  PORT MAP (
    clkout0 => clkout0,
    lock => lock,
    clkin1 => clkin1
  );
