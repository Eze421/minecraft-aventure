/*
 * Diagnóstico individual de lectores RC522 sobre SPI compartido.
 * Mega 2560.
 */

#include <SPI.h>
#include <MFRC522.h>

constexpr byte MAX_READER_COUNT = 9;
constexpr byte ACTIVE_READER_COUNT = 8;

const byte SS_PINS[MAX_READER_COUNT] = {53, 49, 47, 45, 43, 41, 39, 37, 35};
const byte RST_PINS[MAX_READER_COUNT] = {5, 6, 7, 8, 9, 10, 11, 12, 13};

MFRC522 readers[MAX_READER_COUNT] = {
  MFRC522(SS_PINS[0], RST_PINS[0]),
  MFRC522(SS_PINS[1], RST_PINS[1]),
  MFRC522(SS_PINS[2], RST_PINS[2]),
  MFRC522(SS_PINS[3], RST_PINS[3]),
  MFRC522(SS_PINS[4], RST_PINS[4]),
  MFRC522(SS_PINS[5], RST_PINS[5]),
  MFRC522(SS_PINS[6], RST_PINS[6]),
  MFRC522(SS_PINS[7], RST_PINS[7]),
  MFRC522(SS_PINS[8], RST_PINS[8]),
};

unsigned long lastDiagnosticAt = 0;

bool validVersion(byte version) {
  return version != 0x00 && version != 0xFF && version != 0xEE;
}

void setup() {
  Serial.begin(115200);

  // Ningún lector debe estar seleccionado durante el arranque o inicialización.
  for (byte index = 0; index < ACTIVE_READER_COUNT; index++) {
    pinMode(SS_PINS[index], OUTPUT);
    digitalWrite(SS_PINS[index], HIGH);
  }
  pinMode(53, OUTPUT); // Pin SS/SDA del lector 1 también debe ser salida.
  digitalWrite(53, HIGH);

  SPI.begin();
  printDiagnostic();
  Serial.println(F("Acerca una tarjeta para probar la deteccion individual."));
  lastDiagnosticAt = millis();
}

void printDiagnostic() {
  Serial.println(F("========== DIAGNOSTICO RFID =========="));
  for (byte index = 0; index < ACTIVE_READER_COUNT; index++) {
    digitalWrite(SS_PINS[index], HIGH);
    readers[index].PCD_Init();
    delay(20);

    const byte version = readers[index].PCD_ReadRegister(MFRC522::VersionReg);
    Serial.print(F("Lector "));
    Serial.print(index + 1);
    Serial.print(F(": "));

    if (validVersion(version)) {
      Serial.print(F("OK - Version 0x"));
      if (version < 0x10) Serial.print('0');
      Serial.println(version, HEX);
    } else {
      Serial.print(F("ERROR - No responde (Version 0x"));
      if (version < 0x10) Serial.print('0');
      Serial.print(version, HEX);
      Serial.println(F("), revise SDA/RST, 3.3V, GND y SPI"));
    }
    digitalWrite(SS_PINS[index], HIGH);
  }
  Serial.println(F("====================================="));
}

void loop() {
  if (millis() - lastDiagnosticAt >= 5000) {
    printDiagnostic();
    lastDiagnosticAt = millis();
  }

  for (byte index = 0; index < ACTIVE_READER_COUNT; index++) {
    digitalWrite(SS_PINS[index], LOW);
    readers[index].PCD_Init();

    if (readers[index].PICC_IsNewCardPresent() && readers[index].PICC_ReadCardSerial()) {
      Serial.print(F("[TARJETA] Lector "));
      Serial.print(index + 1);
      Serial.print(F(" UID="));
      for (byte byteIndex = 0; byteIndex < readers[index].uid.size; byteIndex++) {
        if (readers[index].uid.uidByte[byteIndex] < 0x10) Serial.print('0');
        Serial.print(readers[index].uid.uidByte[byteIndex], HEX);
      }
      Serial.println();
      readers[index].PICC_HaltA();
      readers[index].PCD_StopCrypto1();
      delay(300);
    }

    digitalWrite(SS_PINS[index], HIGH);
  }
}
