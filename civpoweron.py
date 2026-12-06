#!/usr/bin/env python3
import serial
import sys
import argparse

def parse_address(addr_str):
    """Parses address as hex (0x or h) or decimal integer."""
    addr_lower = addr_str.lower()
    try:
        if addr_lower.startswith('0x'):
            return int(addr_lower, 16)
        elif addr_lower.endswith('h'):
            return int(addr_lower[:-1], 16)
        else:
            return int(addr_lower)
    except ValueError:
        print(f"Error: Could not parse address '{addr_str}'")
        sys.exit(1)

def main():
    parser = argparse.ArgumentParser(description='Send CI-V Power On command to Icom radio.')
    parser.add_argument('port', help='Serial port (e.g., /dev/ttyUSB0)')
    parser.add_argument('address', help='CI-V address (e.g., 0x88, 88h, or 136)')
    parser.add_argument('baud', type=int, nargs='?', default=115200, 
                        help='Baud rate (default: 115200)')
    
    args = parser.parse_args()

    # Internal parameter for FE padding
    # Increase this if the radio is slow to wake over a long cable or level converter
    PREAMBLE_COUNT = 25 
    
    target_addr = parse_address(args.address)
    ctrl_addr = 0xE0  # Standard controller address
    
    # Build the frame:
    # [Padding] + [Preamble] + [Target] + [Source] + [Cmd] + [Sub] + [End]
    preamble = [0xFE] * PREAMBLE_COUNT
    payload = [0xFE, 0xFE, target_addr, ctrl_addr, 0x18, 0x01, 0xFD]
    packet = bytes(preamble + payload)

    try:
        with serial.Serial(args.port, args.baud, timeout=1) as ser:
            print(f"Opening {args.port} at {args.baud} baud...")
            print(f"Sending Power On to CI-V address 0x{target_addr:02X}...")
            
            ser.write(packet)
            ser.flush()
            
            print("Command sent successfully.")
            
    except serial.SerialException as e:
        print(f"Serial Error: {e}")
    except Exception as e:
        print(f"An unexpected error occurred: {e}")

if __name__ == "__main__":
    main()