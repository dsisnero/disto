/*
 * disto_ble - C ABI Bluetooth LE bridge for the disto Crystal client.
 *
 * Implemented in Rust on top of btleplug (Linux/BlueZ, macOS/CoreBluetooth,
 * Windows/WinRT). All functions are blocking and may be called from any thread
 * except a btleplug callback (none are exposed).
 *
 * Status codes are negative; 0 is success.
 */
#ifndef DISTO_BLE_H
#define DISTO_BLE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

#define DISTO_BLE_ABI_VERSION 1

/* Status codes returned by the int32_t functions. */
#define DISTO_BLE_OK 0
#define DISTO_BLE_ERR_ARG (-2)
#define DISTO_BLE_ERR_TIMEOUT (-4)
#define DISTO_BLE_ERR_DISCONNECTED (-5)
#define DISTO_BLE_ERR_TOO_SMALL (-6)
#define DISTO_BLE_ERR_IO (-9)
#define DISTO_BLE_ERR_NOT_FOUND (-10)

/* Opaque connected channel. */
typedef struct disto_ble_channel disto_ble_channel;

/* ABI version. Must equal DISTO_BLE_ABI_VERSION. */
uint32_t disto_ble_abi_version(void);

/* Message for the last failed call on this thread. Never NULL. */
const char *disto_ble_last_error_message(void);

/* Start/stop discovery. Starting twice is harmless. */
int32_t disto_ble_scan_start(void);
int32_t disto_ble_scan_stop(void);

/*
 * Snapshot of discovered devices, one tab-separated line per device:
 *
 *   id \t name \t rssi \t paired \t service-uuid,service-uuid
 *
 * `rssi` is "-" when the platform does not expose it. Returns the number of
 * bytes required; at most `cap` bytes are copied. Call again with a larger
 * buffer if the return value exceeds `cap`.
 */
size_t disto_ble_devices_dump(uint8_t *buffer, size_t cap);

/*
 * Connect, discover GATT, and start buffering notifications.
 *
 * `device_id` is an address ("F8:85:5C:59:F6:31") or the platform peripheral
 * id printed by `disto_ble_devices_dump`. On success `*out` receives an owned
 * channel; release it with `disto_ble_channel_free`.
 */
int32_t disto_ble_connect(const char *device_id, uint32_t timeout_ms,
                          disto_ble_channel **out);

/* Enable notify/indicate on one characteristic. */
int32_t disto_ble_subscribe(disto_ble_channel *channel,
                            const char *characteristic_uuid);

/* Write bytes to one characteristic. */
int32_t disto_ble_write(disto_ble_channel *channel,
                        const char *characteristic_uuid, int32_t with_response,
                        const uint8_t *data, size_t len);

/*
 * Read one characteristic. Returns DISTO_BLE_ERR_TOO_SMALL (and sets
 * `*out_len` to the required size) when the value does not fit.
 */
int32_t disto_ble_read(disto_ble_channel *channel,
                       const char *characteristic_uuid, uint8_t *buffer,
                       size_t cap, uint32_t timeout_ms, size_t *out_len);

/*
 * Pop the next buffered notification. Writes the characteristic UUID into
 * `uuid_buffer` (NUL-terminated) and the value into `buffer`.
 *
 * Returns DISTO_BLE_ERR_TIMEOUT when idle and DISTO_BLE_ERR_DISCONNECTED when
 * the link is gone.
 */
int32_t disto_ble_next_notification(disto_ble_channel *channel,
                                    uint8_t *buffer, size_t cap,
                                    uint8_t *uuid_buffer, size_t uuid_cap,
                                    uint32_t timeout_ms, size_t *out_len);

/*
 * GATT tree, one line per service:
 *
 *   service-uuid \t characteristic-uuid,characteristic-uuid
 *
 * Same buffer convention as `disto_ble_devices_dump`.
 */
size_t disto_ble_services_dump(disto_ble_channel *channel, uint8_t *buffer,
                               size_t cap);

/* 1 while connected, 0 otherwise. */
int32_t disto_ble_is_connected(disto_ble_channel *channel);

/* Drop the link. The channel must still be freed. */
int32_t disto_ble_disconnect(disto_ble_channel *channel);

/* Destroy a channel. Safe on NULL; disconnects first. */
void disto_ble_channel_free(disto_ble_channel *channel);

#ifdef __cplusplus
}
#endif

#endif /* DISTO_BLE_H */
