# AirSense AI ESP32 firmware

This sketch reads the DHT11, MQ-135, and PMS5003T, displays values on a 16x2
I2C LCD, indicates PM2.5 status with three LEDs, sounds an active buzzer in the
prototype high band, and uploads readings to Firebase.

## Wiring (NodeMCU-32S / classic ESP32 DevKit)

Disconnect USB and all external power while wiring. Verify the pin labels on
your exact boards and PMS5003T pin-1 mark before connecting power.

| Part | Connect to ESP32 / supply |
| --- | --- |
| DHT11 VCC / `+` | ESP32 `3V3` |
| DHT11 DATA / `S` | GPIO4 |
| DHT11 GND / `-` | ESP32 GND |
| PMS5003T pin 1 VCC | regulated 5V |
| PMS5003T pin 2 GND | common GND |
| PMS5003T pin 3 SET | leave unconnected (normal mode) |
| PMS5003T pin 4 RXD | GPIO17 (ESP32 TX2, 3.3V) |
| PMS5003T pin 5 TXD | GPIO16 (ESP32 RX2) |
| PMS5003T pin 6 RESET | leave unconnected |
| PMS5003T pins 7 and 8 | leave unconnected |
| MQ-135 VCC | regulated 5V |
| MQ-135 GND | common GND |
| MQ-135 AO | through a 10kΩ/10kΩ divider to GPIO34 (below) |
| MQ-135 DO | leave unconnected |
| I2C LCD SDA / SCL | GPIO21 / GPIO22, through a bidirectional level shifter if the LCD backpack is powered at 5V |
| Green LED | GPIO25 -> 220–330Ω resistor -> LED long leg; short leg -> GND |
| Yellow LED | GPIO26 -> 220–330Ω resistor -> LED long leg; short leg -> GND |
| Red LED | GPIO27 -> 220–330Ω resistor -> LED long leg; short leg -> GND |
| 2-pin active buzzer | Use a transistor driver controlled by GPIO32 (below) |

All grounds must be joined. A recommended power arrangement is ESP32 powered
by USB, with a separate regulated 5V supply rated at least 1A for the MQ-135,
PMS5003T, and a 5V buzzer if used. Join that supply's GND to ESP32 GND. While
USB powers the ESP32, do not connect the separate supply's +5V to ESP32 VIN/5V.

### MQ-135 analog voltage divider

Use two matching 10kΩ resistors:

```text
MQ-135 AO ----[10kΩ]----+---- GPIO34
                        |
                      [10kΩ]
                        |
GND --------------------+---- ESP32 GND
```

MQ-135 raw readings are a relative sensor response, not calibrated CO₂ ppm.
The sensor heater gets hot; keep it away from plastic and fingers. Its readings
need warm-up and calibration before they can support meaningful thresholds.

### 2-pin active buzzer driver

Do not connect the bare buzzer directly to an ESP32 GPIO. Use an NPN transistor
such as a 2N2222 or BC547 as a low-side switch: buzzer `+` to the buzzer's rated
supply, buzzer `-` to transistor collector, transistor emitter to common GND,
and GPIO32 through a 1kΩ resistor to the base. If it is a magnetic buzzer, add
a diode across it with the stripe toward `+`. The sketch drives GPIO32 HIGH to
sound the buzzer. If you do not have an NPN transistor and 1kΩ resistor, leave
the buzzer disconnected until you get them.

## Behavior

- PMS5003T uses UART2 at 9600 baud and GPIO16/17. The sketch validates 32-byte
  frames and their checksum; PM2.5 is read from the atmospheric PM2.5 field.
- DHT11 temperature/humidity and MQ-135 raw ADC are read every 2.5 seconds.
- Green means PM2.5 below 12 µg/m³; yellow means 12 to below 35; red means 35
  or above. These are prototype bands, not official AQI or safety ratings.
- The buzzer pulses briefly once per second in the red band. It is silent when
  PM2.5 data is missing or stale.
- Firebase latest/history/device paths and 10-second upload interval match the
  dashboard. PM2.5 is uploaded with `pm25_available: false` until a valid
  PMS5003T frame arrives.

## Arduino IDE

1. Select **NodeMCU-32S** or the matching **ESP32 Dev Module** board.
2. Install **FirebaseClient**, **DHT sensor library by Adafruit**, **Adafruit
   Unified Sensor**, and **LiquidCrystal I2C**.
3. Copy `secrets.example.h` to `secrets.h` in this folder and fill in Wi-Fi and
   Firebase credentials.
4. Open `airsense_esp32.ino`, select the ESP32 board and COM port, and upload.
5. Open Serial Monitor at 115200 baud. Look for valid PMS5003T PM2.5 messages,
   DHT reads, Wi-Fi connection, and completed Firebase tasks.

The LCD address defaults to `0x27`; change `LCD_I2C_ADDRESS` to `0x3F` if that
is the address of your backpack. The sketch uses `WiFiClientSecure::setInsecure()`
for this prototype; use certificate validation before deployment on an
untrusted network.
