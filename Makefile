.PHONY: test clean
test:
	iverilog -g2012 -Wall -s apb_timer_tb -o sim.out rtl/apb_timer.v tb/apb_timer_tb.v
	vvp sim.out

clean:
	rm -f sim.out apb_timer.vcd
