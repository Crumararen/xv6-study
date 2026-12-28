// Create a zombie process that
// must be reparented at exit.

#include "userspace/libraries/user.h"
#include "kernel/types.h"
#include "kernel/stat.h"

int
main(void)
{
  if(fork() > 0)
    sleep(5);  // Let child exit before parent.
  exit();
}
