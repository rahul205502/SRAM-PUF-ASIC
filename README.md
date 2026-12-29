# SRAM-PUF + AXI4-Lite integration notes

## Included RTL
- `SRAM_CTRL.sv`: replaces the internal SRAM instance with a request/grant/read-valid interface.
- `MAJOR_VOTE.sv`: K-sample majority vote for each of M SRAM words.
- `XOR_OP.sv`: resettable/clearable XOR accumulator.
- `LFSR.sv`: challenge-dependent response generator.
- `PUF_TOP.sv`: connects external SRAM reads, majority voting, XOR and LFSR.
- `ECC_ENCODER.sv`: combinational Hamming SECDED encoder (included for optional use).
- `TOP.sv`: exposes a parallel response instead of making UART the only output.
- `AXI_PUF_INTERFACE.sv`: AXI4-Lite register wrapper.

## Register map
| Offset | Name | Access | Meaning |
|---|---|---|---|
| 0x00 | CONTROL | W | Write bit 0 = start (one-cycle pulse); ignored while busy |
| 0x04 | STATUS | R/W1C | bit 0 busy; bit 1 done sticky; write bit 1 = clear done |
| 0x08 | CHALLENGE | R/W | low N bits are challenge |
| 0x0C | RESPONSE | R | low N bits are raw PUF response |

## SRAM-side interface contract
The PUF's SRAM read interface is independent of AXI:
1. PUF asserts `mem_req` and holds `mem_addr`.
2. SRAM arbiter/controller asserts `mem_grant` when it accepts the request.
3. Controller returns `mem_rdata` with a one-cycle `mem_rvalid` pulse.
4. PUF captures data only on `mem_rvalid`.
5. CPU and PUF must not read/write the same SRAM bank in a conflicting way. Add arbitration and define CPU stall/priority policy.

The code assumes SRAM word addresses 0 through M-1 and a data width of 2*N bits. Adapt `SRAM_ADDR_WIDTH`, address mapping, and data slicing to the real SoC SRAM controller.

## Important physical-design caveat
This RTL performs K reads of each selected SRAM word after the AXI start command. Re-reading a powered SRAM cell normally returns its already-latched value; it does not create K independent power-up entropy samples. If the design requires power-up SRAM PUF values, add a hardware power-on capture path that snapshots the SRAM contents before firmware initialization or other writes. Preserve that snapshot in a protected buffer or reserved SRAM region. The AXI command should trigger PUF processing of the captured snapshot, not first attempt to sample startup entropy after software has modified memory.

## Vivado: create an AXI4-Lite peripheral
1. Open the Vivado project and select **Tools → Create and Package New IP**.
2. Select **Create a new AXI4 peripheral** and choose **Next**.
3. Set a name such as `axi_puf_interface`, version and vendor/library fields; choose a repository location.
4. Select **AXI4-Lite**, **Slave**, a 32-bit data width, and a 6-bit address width (or larger if desired). Configure one interface.
5. Finish the wizard. Vivado creates a packaged peripheral with an AXI slave template, usually with generated `S00_AXI` logic and a top-level IP wrapper.
6. In the generated IP source, keep Vivado's AXI channel handshake logic. Replace/extend the user register logic with the register map above and instantiate `TOP` (or integrate the logic from `AXI_PUF_INTERFACE.sv`). Do not instantiate this standalone wrapper inside another generated AXI slave without removing the duplicate AXI interface.
7. Add the PUF RTL files to the IP's source set: `TOP.sv`, `PUF_TOP.sv`, `SRAM_CTRL.sv`, `MAJOR_VOTE.sv`, `XOR_OP.sv`, `LFSR.sv`, and `ECC_ENCODER.sv`.
8. Add the external SRAM request/response pins to the IP top-level. These pins connect to an SRAM arbiter/controller in the SoC. AXI4-Lite only transports register accesses; it does not replace the SRAM port.
9. Package the IP: **Review and Package → Package IP**. Re-open the IP catalog or refresh the repository.
10. In IP Integrator, add the custom PUF IP and a processor/AXI master. Connect `S_AXI` to the processor's AXI interconnect/SmartConnect.
11. Connect `s_axi_aclk` and `s_axi_aresetn` to the system clock/reset. Run **Connection Automation** for the AXI control interface if offered.
12. Connect the PUF SRAM-side ports to a dedicated SRAM port or an arbiter/adapter. If the SRAM macro has a different protocol, write a small adapter.
13. Assign an address in **Address Editor** (e.g. 0x43C0_0000; choose an unused range in your design). Validate the block design, generate output products, create HDL wrapper, and synthesize.
14. From firmware, write challenge at base+0x08, write 1 to base+0x00, poll base+0x04 bit 1, then read base+0x0C.

## Firmware pseudocode
```c
#define PUF_BASE       0x43C00000u
#define PUF_CONTROL    (*(volatile unsigned int *)(PUF_BASE + 0x00))
#define PUF_STATUS     (*(volatile unsigned int *)(PUF_BASE + 0x04))
#define PUF_CHALLENGE  (*(volatile unsigned int *)(PUF_BASE + 0x08))
#define PUF_RESPONSE   (*(volatile unsigned int *)(PUF_BASE + 0x0C))

PUF_CHALLENGE = challenge;
PUF_CONTROL = 1u;
while ((PUF_STATUS & 0x2u) == 0u) { }
response = PUF_RESPONSE;
PUF_STATUS = 0x2u; // clear sticky DONE
```

## Validation checklist
- Simulate AW and W arriving in different cycles, and BREADY/RREADY backpressure.
- Simulate SRAM grant delayed by several cycles and read-valid delayed after grant.
- Test K odd (recommended) and verify ties are not possible for odd K.
- Test N <= 32 because the current AXI response register is 32 bits.
- Confirm actual SRAM word width and whether the PUF needs all bits or only selected slices.
- Confirm the real SRAM controller's grant/rvalid timing and adapt the adapter.
