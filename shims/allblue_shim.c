#include <allblue/allblue.h>
#include <stdarg.h>
#include <stdio.h>
#include <string.h>

/*
 * Thin C boundary for the Crystal transport.
 *
 * allblue discovery is callback-driven and the callback runs on an allblue
 * driver thread. Calling into the Crystal runtime there would be unsafe, so
 * this shim registers a no-op callback and leaves device snapshots to
 * `allblue_devices`, which Crystal reads synchronously.
 */

static allblue_discoverer_t *g_discoverer = NULL;

static void ignore_device(const allblue_device_t *device, void *user_data) {
  (void)device;
  (void)user_data;
}

int disto_allblue_scan_start(void) {
  if (g_discoverer != NULL) {
    return ALLBLUE_OK;
  }
  return allblue_discover(ALLBLUE_TRANSPORT_BLE, NULL, ignore_device, NULL,
                          &g_discoverer);
}

void disto_allblue_scan_stop(void) {
  if (g_discoverer != NULL) {
    allblue_discover_stop(g_discoverer);
    g_discoverer = NULL;
  }
}

static size_t append(char *buf, size_t cap, size_t used, const char *fmt, ...) {
  va_list args;
  va_start(args, fmt);
  int written = vsnprintf(used < cap ? buf + used : NULL,
                          used < cap ? cap - used : 0, fmt, args);
  va_end(args);
  if (written < 0) {
    return used;
  }
  return used + (size_t)written;
}

/*
 * Serialize BLE devices as tab-separated lines:
 *   id \t name \t rssi \t paired \t service-uuid,service-uuid
 * Returns the number of bytes required (may exceed cap); Crystal retries with
 * a larger buffer when needed.
 */
size_t disto_allblue_devices_dump(char *buf, size_t cap) {
  allblue_device_t *devices = NULL;
  size_t count = 0;
  allblue_status_t status =
      allblue_devices(ALLBLUE_TRANSPORT_BLE, NULL, NULL, &devices, &count);
  if (status != ALLBLUE_OK) {
    if (devices != NULL) {
      allblue_devices_free(devices, count);
    }
    return 0;
  }

  size_t used = 0;
  for (size_t i = 0; i < count; i++) {
    const allblue_device_t *device = &devices[i];
    used = append(buf, cap, used, "%s\t%s\t%d\t%d\t",
                  device->id != NULL ? device->id : "",
                  device->name != NULL ? device->name : "", device->rssi,
                  device->paired);
    for (size_t j = 0; j < device->service_uuids_len; j++) {
      const char *uuid = device->service_uuids[j];
      used = append(buf, cap, used, "%s%s", j == 0 ? "" : ",",
                    uuid != NULL ? uuid : "");
    }
    used = append(buf, cap, used, "\n");
  }

  allblue_devices_free(devices, count);
  return used;
}

int disto_allblue_open_ble(const char *device_id, const char *service_uuid,
                           const char *write_uuid, const char *notify_uuid,
                           uint32_t timeout_ms, allblue_channel_t **out) {
  allblue_ble_open_opts_t opts = {0};
  opts.struct_size = sizeof(opts);
  opts.device_id = device_id;
  opts.profile = ALLBLUE_BLE_PROFILE_CUSTOM;
  opts.service_uuid = service_uuid;
  opts.write_uuid = write_uuid;
  opts.notify_uuid = notify_uuid;
  opts.write_with_response = 1;
  opts.write_mode = ALLBLUE_WRITE_CHUNKED;
  opts.connect_timeout_ms = timeout_ms;
  opts.ring_capacity = 8192;
  return allblue_open_ble(&opts, out);
}
