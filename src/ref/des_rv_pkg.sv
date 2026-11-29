// Stream payloads shared by the reference wrappers (des_ao_rv, des_po_rv) and
// the fw-hdl model, so both sides of a side-by-side bench carry the same bits
// on fw-style ready/valid pins (`<ep>`, `<ep>_valid`, `<ep>_ready`).
package des_rv_pkg;

    // One block to encrypt or decrypt. `key` is the 56-bit key without parity
    // bits, as the freecores core takes it (the parity bit of each key byte,
    // its LSB, is dropped).
    typedef struct packed {
        bit        decrypt;
        bit [55:0] key;
        bit [63:0] data;
    } des_req_t;

    // The result block.
    typedef struct packed {
        bit [63:0] data;
    } des_rsp_t;

endpackage
