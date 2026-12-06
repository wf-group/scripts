#!/usr/bin/env python3
import sys
import argparse
import serial

def main():
    # Set up argument parsing
    parser = argparse.ArgumentParser(description="Test a serial port for an Icom CI-V radio.")
    parser.add_argument("port", help="Serial port (e.g., /dev/ttyUSB0)")
    parser.add_argument("baudrate", type=int, help="Baud rate (e.g., 9600)")
    parser.add_argument("address", nargs="?", default="0x00", 
                        help="Optional target CI-V address (integer or hex prefixed with 0x). Default is 0x00.")
    
    args = parser.parse_args()

    # Parse the target address
    try:
        if args.address.lower().startswith('0x'):
            target_address = int(args.address, 16)
        else:
            target_address = int(args.address)
            
        if not (0x00 <= target_address <= 0xFF):
            raise ValueError
    except ValueError:
        print("Error: Address must be a valid integer or hex string between 0 and 255 (0xFF).")
        sys.exit(1)

    # Standard CI-V Controller Address
    controller_address = 0xE0 
    
    # CI-V Command: Read Transceiver ID (0x19 0x00)
    command = 0x19
    subcommand = 0x00

    # Build the CI-V Frame
    # Format: [Preamble] [Preamble] [Target] [Source] [Command] [Subcommand] [EOM]
    civ_frame = bytearray([
        0xFE, 0xFE,             # Preamble
        target_address,         # Target radio address
        controller_address,     # Source (PC controller) address
        command,                # Command
        subcommand,             # Sub-command
        0xFD                    # End of Message
    ])

    print(f"Opening port {args.port} at {args.baudrate} baud...")
    
    try:
        # Open serial port with a 1-second timeout
        ser = serial.Serial(port=args.port, baudrate=args.baudrate, timeout=1.0)
    except serial.SerialException as e:
        print(f"Failed to open serial port: {e}")
        sys.exit(1)

    try:
        # Send the command
        hex_sent = " ".join(f"{b:02X}" for b in civ_frame)
        print(f"Sending:  {hex_sent}")
        ser.write(civ_frame)

        # Read traffic for 1 second. 
        # Asking for a large chunk of bytes forces pyserial to wait until the 1-second timeout hits.
        response = ser.read(1024)

        if response:
            hex_received = " ".join(f"{b:02X}" for b in response)
            print(f"Received: {hex_received}")
            
            # Note on CI-V interfaces: 
            # Because TX and RX are tied together on a single-wire bus, 
            # you will usually see the command you sent echoed back at the start of the received buffer.
        else:
            print("Received: No response (Timed out after 1 second).")

    except KeyboardInterrupt:
        print("\nOperation cancelled by user.")
    except Exception as e:
        print(f"An error occurred: {e}")
    finally:
        ser.close()

if __name__ == "__main__":
    main()
