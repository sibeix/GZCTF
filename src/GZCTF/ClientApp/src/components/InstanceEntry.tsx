import { Button, Group, SimpleGrid, Stack, Text } from '@mantine/core'
import { useDebouncedCallback, useDebouncedState } from '@mantine/hooks'
import { showNotification } from '@mantine/notifications'
import { mdiCheck, mdiExclamation } from '@mdi/js'
import { Icon } from '@mdi/react'
import dayjs from 'dayjs'
import duration from 'dayjs/plugin/duration'
import { FC, useEffect, useRef, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { InstanceAddress } from '@Components/InstanceAddress'
import { useConfig } from '@Hooks/useConfig'
import { ClientFlagContext } from '@Api'

dayjs.extend(duration)

interface InstanceEntryProps {
  test?: boolean
  label?: string
  context: ClientFlagContext
  disabled?: boolean
  onCreate?: () => void
  onExtend?: () => void
  onDestroy?: () => void
}

interface CountdownProps {
  time?: number | null
  onTimeout?: () => void
  extendEnabled: boolean
  enableExtend: () => void
}

const Countdown: FC<CountdownProps> = (props) => {
  const { time, onTimeout, extendEnabled, enableExtend } = props
  const { config } = useConfig()
  const [now, setNow] = useState(dayjs())
  // latch that is never rendered, so a ref is enough
  const timeoutExecuted = useRef(false)
  const end = time ? dayjs(time) : now.add(config.defaultLifetime ?? 120, 'minutes')

  const countdown = dayjs.duration(end.diff(now))

  useEffect(() => {
    if (dayjs() > end) return
    const interval = setInterval(() => setNow(dayjs()), 1000)
    return () => clearInterval(interval)
  }, [])

  useEffect(() => {
    if (!extendEnabled && config.renewalWindow && countdown.asMinutes() < config.renewalWindow) enableExtend()

    const isExpired = countdown.asSeconds() <= 0
    if (isExpired && !timeoutExecuted.current && onTimeout) {
      timeoutExecuted.current = true
      onTimeout()
    }

    if (!isExpired && timeoutExecuted.current) {
      timeoutExecuted.current = false
    }
  }, [countdown, config.renewalWindow, onTimeout])

  return (
    <Text span fw="bold">
      {countdown.asSeconds() > 0 ? countdown.format('HH:mm:ss') : '00:00:00'}
    </Text>
  )
}

export const InstanceEntry: FC<InstanceEntryProps> = (props) => {
  const { test: isPreview, label, context, disabled, onCreate, onDestroy } = props
  const { config } = useConfig()
  const withContainer = !!context.instanceEntry
  const [canExtend, setCanExtend] = useDebouncedState(false, 500)

  const { t } = useTranslation()

  const enableExtend = useDebouncedCallback(() => {
    showNotification({
      color: 'orange',
      title: t('challenge.notification.instance.extend.note.title'),
      message: t('challenge.notification.instance.extend.note.message'),
      icon: <Icon path={mdiExclamation} size={1} />,
    })
    setCanExtend(true)
  }, 100)

  useEffect(() => {
    const countdown = dayjs.duration(dayjs(context.closeTime ?? 0).diff(dayjs()))
    setCanExtend(countdown.asMinutes() < (config.renewalWindow ?? 10))
  }, [context, config.renewalWindow])

  const onExtend = () => {
    if (!canExtend || !props.onExtend) return

    props.onExtend()

    showNotification({
      color: 'teal',
      title: t('challenge.notification.instance.extend.success.title'),
      message: t('challenge.notification.instance.extend.success.message'),
      icon: <Icon path={mdiCheck} size={1} />,
    })

    setCanExtend(false)
  }

  if (!withContainer) {
    return isPreview ? (
      <Text size="md" c="dimmed" fw="bold" pt={30}>
        {t('challenge.content.instance.test.no_container')}
      </Text>
    ) : (
      <Group justify="space-between" wrap="nowrap">
        <Stack align="left" gap={0}>
          <Text size="sm" fw="bold">
            {t('challenge.content.instance.no_container.message')}
          </Text>
          <Text size="xs" c="dimmed" fw="bold">
            {t('challenge.content.instance.no_container.note', {
              min: config.defaultLifetime,
            })}
          </Text>
        </Stack>

        <Button onClick={onCreate} disabled={disabled} loading={disabled}>
          {t('challenge.button.instance.create')}
        </Button>
      </Group>
    )
  }

  return (
    <Stack gap="sm" w="100%">
      {context.instanceEntries?.length ? (
        isPreview ? (
          <>
            <Text size="sm" fw="bold">
              {t('challenge.content.instance.entry.label')}
            </Text>
            <SimpleGrid cols={{ base: 1, sm: 2, lg: 3, w18: 4 }} spacing="sm" verticalSpacing="xs">
              {context.instanceEntries.map(({ entry, port }, index) => (
                <InstanceAddress
                  key={entry + '/' + index}
                  instanceEntry={entry}
                  entryIndex={index}
                  adminPort={port}
                  isPreview
                  compactLabel
                  label={label && label + ' #' + (index + 1)}
                />
              ))}
            </SimpleGrid>
          </>
        ) : (
          <Stack gap="xs">
            {context.instanceEntries.map(({ entry }, index) => (
              <InstanceAddress
                key={entry + '/' + index}
                instanceEntry={entry}
                entryIndex={index}
                label={label && label + ' #' + (index + 1)}
              />
            ))}
          </Stack>
        )
      ) : (
        <InstanceAddress instanceEntry={context.instanceEntry!} isPreview={isPreview} label={label} />
      )}
      {!isPreview && (
        <Group justify="space-between" wrap="nowrap">
          <Stack align="left" gap={0}>
            <Text size="sm" fw={600}>
              {t('challenge.content.instance.actions.count_down')}
              <Countdown
                time={context.closeTime}
                extendEnabled={canExtend}
                enableExtend={enableExtend}
                onTimeout={onDestroy}
              />
            </Text>
            <Text size="xs" c="dimmed" fw={600}>
              {t('challenge.content.instance.actions.note', { min: config.renewalWindow })}
            </Text>
          </Stack>
          <Group justify="right" wrap="nowrap" gap="xs">
            <Button color="orange" onClick={onExtend} disabled={!canExtend || disabled}>
              {t('challenge.button.instance.extend')}
            </Button>
            <Button color="red" onClick={onDestroy} disabled={disabled}>
              {t('challenge.button.instance.destroy')}
            </Button>
          </Group>
        </Group>
      )}
    </Stack>
  )
}
