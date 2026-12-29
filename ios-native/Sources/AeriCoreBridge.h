#include <stdint.h>
#include <stdbool.h>
uint32_t aeri_core_abi_version(void);
char *aeri_queue_apply(const char *input);
void aeri_string_free(char *ptr);
double aeri_clock_position(double sample,double length,double age,double rate,bool playing);
double aeri_seek_position(double sample,double length);

void *aeri_link_new(const char *);
void aeri_link_free(void *);
char *aeri_link_io(void *, const char *);
